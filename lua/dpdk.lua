---------------------------------
--- @file dpdk.lua
--- @brief DPDK ...
--- @todo TODO docu
---------------------------------

--- high-level dpdk wrapper
local mod = {}
local libmoon = require "libmoon"
local dpdkc  = require "dpdkc"
local ffi    = require "ffi"
local log    = require "log"

-- DPDK mbuf flags (/lib/librte_mbuf/rte_mbuf_core.h)
mod.PKT_RX_VLAN					= bit.lshift(1ULL, 0)
mod.PKT_RX_RSS_HASH				= bit.lshift(1ULL, 1)
mod.PKT_RX_FDIR					= bit.lshift(1ULL, 2)
mod.PKT_RX_L4_CKSUM_BAD			= bit.lshift(1ULL, 3)
mod.PKT_RX_IP_CKSUM_BAD			= bit.lshift(1ULL, 4)
mod.PKT_RX_EIP_CKSUM_BAD		= bit.lshift(0ULL, 5)
mod.PKT_RX_VLAN_STRIPPED		= bit.lshift(1ULL, 6)
mod.PKT_RX_IP_CKSUM_GOOD		= bit.lshift(1ULL, 7)
mod.PKT_RX_IPV6_HDR_EXT			= bit.lshift(1ULL, 8)
mod.PKT_RX_IEEE1588_PTP			= bit.lshift(1ULL, 9)
mod.PKT_RX_IEEE1588_TMST		= bit.lshift(1ULL, 10)
mod.PKT_RX_FDIR_ID				= bit.lshift(1ULL, 13)
mod.PKT_RX_FDIR_FLX				= bit.lshift(1ULL, 14)
mod.PKT_RX_QINQ_STRIPPED		= bit.lshift(1ULL, 15)
mod.PKT_RX_LRO					= bit.lshift(1ULL, 16)
mod.PKT_RX_TIMESTAMP			= bit.lshift(1ULL, 17)
mod.PKT_RX_SEC_OFFLOAD			= bit.lshift(1ULL, 18)
mod.PKT_RX_SEC_OFFLOAD_FAILED	= bit.lshift(1ULL, 19)
mod.PKT_RX_QINQ					= bit.lshift(1ULL, 20)
mod.PKT_RX_OUTER_L4_CKSUM_BAD	= bit.lshift(1ULL, 21)
mod.PKT_RX_OUTER_L4_CKSUM_GOOD	= bit.lshift(1ULL, 22)

mod.PKT_TX_OUTER_UDP_CKSUM		= bit.lshift(1ULL, 41)
mod.PKT_TX_UDP_SEG				= bit.lshift(1ULL, 42)
mod.PKT_TX_SEC_OFFLOAD			= bit.lshift(1ULL, 43)
mod.PKT_TX_MACSEC				= bit.lshift(1ULL, 44)

mod.PKT_TX_NO_CRC_CSUM		= bit.lshift(1ULL, 63)
mod.PKT_TX_QINQ				= bit.lshift(1ULL, 49)
mod.PKT_TX_TCP_SEG			= bit.lshift(1ULL, 50)
mod.PKT_TX_IEEE1588_TMST	= bit.lshift(1ULL, 51)
mod.PKT_TX_L4_NO_CKSUM		= bit.lshift(0ULL, 52)
mod.PKT_TX_TCP_CKSUM		= bit.lshift(1ULL, 52)
mod.PKT_TX_SCTP_CKSUM		= bit.lshift(2ULL, 52)
mod.PKT_TX_UDP_CKSUM		= bit.lshift(3ULL, 52)
mod.PKT_TX_L4_MASK			= bit.lshift(3ULL, 52)
mod.PKT_TX_IP_CKSUM			= bit.lshift(1ULL, 54)
mod.PKT_TX_IPV4				= bit.lshift(1ULL, 55)
mod.PKT_TX_IPV6				= bit.lshift(1ULL, 56)
mod.PKT_TX_VLAN				= bit.lshift(1ULL, 57)
mod.PKT_TX_OUTER_IP_CKSUM	= bit.lshift(1ULL, 58)
mod.PKT_TX_OUTER_IPV4		= bit.lshift(1ULL, 59)
mod.PKT_TX_OUTER_IPV6		= bit.lshift(1ULL, 60)

-- flow types
mod.RTE_ETH_FLOW_UNKNOWN            = 0
mod.RTE_ETH_FLOW_RAW                = 1
mod.RTE_ETH_FLOW_IPV4               = 2
mod.RTE_ETH_FLOW_FRAG_IPV4          = 3
mod.RTE_ETH_FLOW_NONFRAG_IPV4_TCP   = 4
mod.RTE_ETH_FLOW_NONFRAG_IPV4_UDP	= 5
mod.RTE_ETH_FLOW_NONFRAG_IPV4_SCTP	= 6
mod.RTE_ETH_FLOW_NONFRAG_IPV4_OTHER = 7
mod.RTE_ETH_FLOW_IPV6               = 8
mod.RTE_ETH_FLOW_FRAG_IPV6          = 9
mod.RTE_ETH_FLOW_NONFRAG_IPV6_TCP   = 10
mod.RTE_ETH_FLOW_NONFRAG_IPV6_UDP   = 11
mod.RTE_ETH_FLOW_NONFRAG_IPV6_SCTP  = 12
mod.RTE_ETH_FLOW_NONFRAG_IPV6_OTHER = 13
mod.RTE_ETH_FLOW_L2_PAYLOAD         = 14
mod.RTE_ETH_FLOW_IPV6_EX            = 15
mod.RTE_ETH_FLOW_IPV6_TCP_EX        = 16
mod.RTE_ETH_FLOW_IPV6_UDP_EX        = 17
mod.RTE_ETH_FLOW_PORT      			= 18
mod.RTE_ETH_FLOW_VXLAN    			= 19
mod.RTE_ETH_FLOW_GENEVE      		= 20
mod.RTE_ETH_FLOW_NVGRE      		= 21
mod.RTE_ETH_FLOW_VXLAN_GPE      	= 22
mod.RTE_ETH_FLOW_GTPU      			= 23
mod.RTE_ETH_FLOW_MAX                = 24

-- RSS flags
mod.ETH_RSS_IPV4               = bit.lshift(1ULL, mod.RTE_ETH_FLOW_IPV4)
mod.ETH_RSS_FRAG_IPV4          = bit.lshift(1ULL, mod.RTE_ETH_FLOW_FRAG_IPV4)
mod.ETH_RSS_NONFRAG_IPV4_TCP   = bit.lshift(1ULL, mod.RTE_ETH_FLOW_NONFRAG_IPV4_TCP)
mod.ETH_RSS_NONFRAG_IPV4_UDP   = bit.lshift(1ULL, mod.RTE_ETH_FLOW_NONFRAG_IPV4_UDP)
mod.ETH_RSS_NONFRAG_IPV4_SCTP  = bit.lshift(1ULL, mod.RTE_ETH_FLOW_NONFRAG_IPV4_SCTP)
mod.ETH_RSS_NONFRAG_IPV4_OTHER = bit.lshift(1ULL, mod.RTE_ETH_FLOW_NONFRAG_IPV4_OTHER)
mod.ETH_RSS_IPV6               = bit.lshift(1ULL, mod.RTE_ETH_FLOW_IPV6)
mod.ETH_RSS_FRAG_IPV6          = bit.lshift(1ULL, mod.RTE_ETH_FLOW_FRAG_IPV6)
mod.ETH_RSS_NONFRAG_IPV6_TCP   = bit.lshift(1ULL, mod.RTE_ETH_FLOW_NONFRAG_IPV6_TCP)
mod.ETH_RSS_NONFRAG_IPV6_UDP   = bit.lshift(1ULL, mod.RTE_ETH_FLOW_NONFRAG_IPV6_UDP)
mod.ETH_RSS_NONFRAG_IPV6_SCTP  = bit.lshift(1ULL, mod.RTE_ETH_FLOW_NONFRAG_IPV6_SCTP)
mod.ETH_RSS_NONFRAG_IPV6_OTHER = bit.lshift(1ULL, mod.RTE_ETH_FLOW_NONFRAG_IPV6_OTHER)
mod.ETH_RSS_L2_PAYLOAD         = bit.lshift(1ULL, mod.RTE_ETH_FLOW_L2_PAYLOAD)
mod.ETH_RSS_IPV6_EX            = bit.lshift(1ULL, mod.RTE_ETH_FLOW_IPV6_EX)
mod.ETH_RSS_IPV6_TCP_EX        = bit.lshift(1ULL, mod.RTE_ETH_FLOW_IPV6_TCP_EX)
mod.ETH_RSS_IPV6_UDP_EX        = bit.lshift(1ULL, mod.RTE_ETH_FLOW_IPV6_UDP_EX)
mod.ETH_RSS_PORT       		   = bit.lshift(1ULL, mod.RTE_ETH_FLOW_PORT)
mod.ETH_RSS_VXLAN       	   = bit.lshift(1ULL, mod.RTE_ETH_FLOW_VXLAN)
mod.ETH_RSS_GENEVE       	   = bit.lshift(1ULL, mod.RTE_ETH_FLOW_GENEVE)
mod.ETH_RSS_NVGRE       	   = bit.lshift(1ULL, mod.RTE_ETH_FLOW_NVGRE)
mod.ETH_RSS_GTPU       		   = bit.lshift(1ULL, mod.RTE_ETH_FLOW_GTPU)
mod.ETH_RSS_ETH      		   = bit.lshift(1ULL, 24)
mod.ETH_RSS_S_VLAN      	   = bit.lshift(1ULL, 25)
mod.ETH_RSS_C_VLAN      	   = bit.lshift(1ULL, 26)
mod.ETH_RSS_ESP      		   = bit.lshift(1ULL, 27)
mod.ETH_RSS_AH      		   = bit.lshift(1ULL, 28)
mod.ETH_RSS_L2TPV3      	   = bit.lshift(1ULL, 29)
mod.ETH_RSS_PFCP      		   = bit.lshift(1ULL, 30)

-- Used to combine with above ETH_RSS_* for more specific input selection
mod.ETH_RSS_L3_SRC_ONLY        = bit.lshift(1ULL, 63)
mod.ETH_RSS_L3_DST_ONLY        = bit.lshift(1ULL, 62)
mod.ETH_RSS_L4_SRC_ONLY        = bit.lshift(1ULL, 61)
mod.ETH_RSS_L4_DST_ONLY        = bit.lshift(1ULL, 60)
mod.ETH_RSS_L2_SRC_ONLY        = bit.lshift(1ULL, 59)
mod.ETH_RSS_L2_DST_ONLY        = bit.lshift(1ULL, 58)

--- Do not call dpdk.init() automatically on startup.
--- You must not call any DPDK functions prior to invoking libmoon.init().
function mod.skipInit()
	libmoon.config.skipInit = true
end

--- Initializes DPDK. Called automatically on startup unless
--- libmoon.skipInit() is called before master().
function mod.init()
	local cfgFile = libmoon.config.dpdkConfig
	log:info("Initializing DPDK. This will take a few seconds...")
	-- find config file
	local cfgFileLocations
	if cfgFile then
		cfgFileLocations = { cfgFile }
	else
		cfgFileLocations = {
			"./dpdk-conf.lua",
			libmoon.config.basePath .. "/dpdk-conf.lua",
			"/etc/libmoon/dpdk-conf.lua"
		}
	end
	local cfg
	for _, f in ipairs(cfgFileLocations) do
		if fileExists(f) then
			local cfgScript = loadfile(f)
			setfenv(cfgScript, setmetatable({ DPDKConfig = function(arg) cfg = arg end }, { __index = _G }))
			local ok, err = pcall(cfgScript)
			if not ok then
				log:error("Could not load DPDK config: " .. err)
				return false
			end
			if not cfg then
				log:error("Config file does not contain DPDKConfig statement")
				return false
			end
			cfg.name = f
			break
		end
	end
	if not cfg then
		log:warn("No DPDK config found, using defaults")
		cfg = {}
	end
	-- load config
	local coreMask
	if not cfg.cores then
		-- default: use all the cores
		local cpus = io.open("/proc/cpuinfo", "r")
		cfg.cores = {}
		for cpu in cpus:read("*a"):gmatch("processor	: (%d+)") do
			cfg.cores[#cfg.cores + 1] = tonumber(cpu)
		end
		cpus:close()
	end
	table.sort(cfg.cores)
	libmoon.config.cores = cfg.cores
	libmoon.config.numSharedCores = cfg.sharedCores or 8
	local coreMask = 0ULL
	for i, v in ipairs(cfg.cores) do
		coreMask = bit.bor(coreMask, bit.lshift(1ULL, v))
	end
	local argv = { "libmoon" }
	-- core mapping, shared cores use the highest IDs
	local maxCore = cfg.cores[#cfg.cores]
	if libmoon.config.includeSharedCores then
		maxCore = maxCore - libmoon.config.numSharedCores---Required in order to use some specific hosts for execution host
	end
	local coreMapping = ("%d-%d,(%d-%d)@%d"):format(cfg.cores[1], maxCore, maxCore + 1, maxCore + libmoon.config.numSharedCores, cfg.cores[1])
	argv[#argv + 1] = ("--lcores=%s"):format(coreMapping)

	argv[#argv + 1] = "--legacy-mem" --- Add the support for using old memory system (all reserved in the beginning)

	if cfg.pciBlacklist then
		if type(cfg.pciBlacklist) == "table" then
			for i, v in ipairs(cfg.pciBlacklist) do
				argv[#argv + 1] = "--block=" .. v
			end
		else
			log:warn("Need a list for the PCI black list")
		end
	end

	if cfg.pciWhitelist then
		if type(cfg.pciWhitelist) == "table" then
			for i, v in ipairs(cfg.pciWhitelist) do
				argv[#argv + 1] = "--allow=" .. v
			end
		else
			log:warn("Need a list for the PCI white list")
		end
	end
	if cfg.cli then
		for i, v in ipairs(cfg.cli) do
			argv[#argv + 1] = v
		end
	end


	local argc = #argv
	dpdkc.rte_eal_init(argc, ffi.new("const char*[?]", argc, argv))
	local device = require "device"
	local devices = device.getDevices()
	log:info("Found %d usable devices:", #devices)
	for _, device in ipairs(devices) do
		printf("   Device %d: %s (%s)", device.id, device.mac, green(device.name))
	end
	dpdkc.init_timestamp_dynfield_offset()

	-- disable vector receive and transmit functions.
	-- This is necessary, because RX and TX timestamps are only processed in the
	-- scalar function for E810 NICs. Vector TX and RX funtions can be activated by calling
	-- function "dpdkc.rte_vect_set_max_simd_bitwidth(512)".
	-- This may break timestamping on Intel E810 VFs and PFs
	dpdkc.rte_vect_set_max_simd_bitwidth(64)

	return true
end


return mod
