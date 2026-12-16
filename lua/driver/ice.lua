--- ice-specific code
local dev = {}

local dpdkc = require "dpdkc"
local ffi   = require "ffi"
local log   = require "log"
local eth   = require "proto.ethernet"

dev.e810						= true
dev.supportsFdir  				= true
dev.useTimsyncIds 				= false
dev.embeddedTimestampInPacket	= true
dev.customRateLimitPerQueue		= true
dev.skipSync					= true

dev.txStatsIgnoreCrc			= true
dev.rxStatsIgnoreCrc			= true

-- overhead per packet and maximum packet rate for use with crc rate limiting
dev.packetOverhead				= 24 --byte
dev.maxPacketRate				= 30 --Mpps
dev.lineRate 					= 100 --Gbps

-- convert a rate in Mbit/s (incl. CRC) to the kbit/s value for the driver
function dev:getRateLimitValue(rate)
	-- The rate limiter runs 5% faster than the driver assumes
	local kbps = math.floor(rate * 1000 / 1.05 + 0.5)
	-- The driver encodes rates of about one byte per scheduler clock cycle (3750 Mbit/s) as 0 due to a rounding
	-- error in ice_sched_calc_wakeup(). The NIC rejects this and keeps the previous limit, so use the next lower value.
	if kbps >= 3571429 and kbps <= 3571785 then
		kbps = 3571428
	end
	return kbps
end

-- set global rate limiting
function dev:setRate(rate)
	dpdkc.ice_set_bw_limit(self.id, self:getRateLimitValue(rate))
end

-- remove previous filters and add new filter to direct L2 PTP packets to the specified queue
function dev:filterL2Timestamps(queue)
	local qid = type(queue) == "number" and queue or queue.qid
	if qid == 0 then
		self:flushFilter()
	else
		self:l2Filter(eth.TYPE_PTP, queue)
	end
end

-- initalize the PTP hardware (same as for single packets in dev:enableRxTimestamps)
function dev:enableRxTimestampsAllPackets()
	dpdkc.ice_take_timer_ownership(self.id)
	dpdkc.rte_eth_timesync_enable(self.id)
	self:resetTimeCounters()
end

-- initalize the PTP hardware 
function dev:enableRxTimestamps(queue, udpPort)
	dpdkc.ice_take_timer_ownership(self.id)
	dpdkc.rte_eth_timesync_enable(self.id)
	self:resetTimeCounters()
end

-- initalize the PTP hardware and initialize variables for handling TX timestamp overflow
function dev:enableTxTimestamps(queue)
	dpdkc.ice_take_timer_ownership(self.id)
	dpdkc.rte_eth_timesync_enable(self.id)
	self:resetTimeCounters()
end

function dev:resetTimeCounters()
	local ts = ffi.new("struct timespec")
	ts.tv_sec = 0
	ts.tv_nsec = 0
	dpdkc.rte_eth_timesync_write_time(self.id, ts)
	dpdkc.ice_reset_timer(self.id)
end

-- return timer value of the PTP timer on the E810 controller
function dev:readTime()
	return tonumber(dpdkc.ice_read_current_timer(self.id))
end

dev.timeRegisters = {0, 0, 0, 0}

function dev:hasRxTimestamp() return 1 end

-- this function is called from the filter module to get a DPDK generic flow API pattern list
-- the pattern uses a RAW Filter to match all IPv4 UDP Packets, which have the correct ptpType and version
-- in the first two bytes of the UDP payload (tested on E810-XXV)
function dev:getUdpTimestampFilter(ptpType, ver)
	local versionHexString = string.format("%02x", ptpType%256)..string.format("%02x", ver%256)

	-- set the flow items (filters)
	patternString = "00000000000000000000000008004500002e000000004011ae07c0a802050a01000a040004d2001a2a1d"..versionHexString
	maskString =    "000000000000000000000000000000000000000000000000000000000000000000000000000000000000ffff"
	local rawPattern =  ffi.new("char[?]", #patternString+1, patternString)
	local rawMask = ffi.new("char[?]", #maskString+1, maskString)

	-- match IPv4, with an ethertype corresponding to UDP, which an addional flex byte filter
	-- the offset of the RAW pattern is specified from the start of the ethernet frame
	local filters = ffi.new("struct rte_flow_item[2]", {		
		ffi.new("struct rte_flow_item", {
			type = ffi.C.RTE_FLOW_ITEM_TYPE_RAW,
			spec = ffi.new("struct rte_flow_item_raw", {
				pattern = rawPattern
			}),
			mask = ffi.new("struct rte_flow_item_raw", {
				pattern = rawMask
			})
		}),
		ffi.new("struct rte_flow_item", { type = ffi.C.RTE_FLOW_ITEM_TYPE_END })
	})

	return filters
end

return dev
