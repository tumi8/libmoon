---------------------------------
--- @file dpdkc.lua
--- @brief DPDKc ...
--- @todo TODO docu
---------------------------------

--- low-level dpdk wrapper
local ffi = require "ffi"

-- structs
ffi.cdef[[
	/**
	* State of an lcore.
	*/
	enum rte_lcore_state_t {
		WAIT,
		/**< waiting for new command */
		RUNNING,
		/**< executing command */
	};

	enum rte_eth_err_handle_mode {
		/** No error handling modes are supported. */
		RTE_ETH_ERROR_HANDLE_MODE_NONE,
		/** Passive error handling, after the PMD detects that a reset is required,
		* the PMD reports @see RTE_ETH_EVENT_INTR_RESET event,
		* and the application invokes @see rte_eth_dev_reset to recover the port.
		*/
		RTE_ETH_ERROR_HANDLE_MODE_PASSIVE,
		/** Proactive error handling, after the PMD detects that a reset is required,
		* the PMD reports @see RTE_ETH_EVENT_ERR_RECOVERING event,
		* do recovery internally, and finally reports the recovery result event
		* (@see RTE_ETH_EVENT_RECOVERY_*).
		*/
		RTE_ETH_ERROR_HANDLE_MODE_PROACTIVE,
	};

	// packets/mbufs

	struct mempool {
	}; // dummy struct, only needed to associate it with a metatable

	typedef uint64_t rte_iova_t;
	typedef void (*rte_mbuf_extbuf_free_callback_t)(void *addr, void *opaque);
	
	struct rte_mbuf_sched {
		uint32_t queue_id;   /**< Queue ID. */
		uint8_t traffic_class;
		/**< Traffic class ID. Traffic class 0
		 * is the highest priority traffic class.
		 */
		uint8_t color;
		/**< Color. @see enum rte_color.*/
		uint16_t reserved;   /**< Reserved. */
	}; /**< Hierarchical scheduler */
	
	struct rte_mbuf_ext_shared_info {
		rte_mbuf_extbuf_free_callback_t free_cb; /**< Free callback function */
		void *fcb_opaque;                        /**< Free callback argument */
		uint16_t refcnt;
	};
	
	struct rte_mbuf {
		void *buf_addr;           /**< Virtual address of segment buffer. */
		/**
		* Physical address of segment buffer.
		* DPDK is built with RTE_IOVA_IN_MBUF=1 (meson default enable_iova_as_pa=true),
		* so buf_iova is here and the next pointer is in the second cache line.
		*/
		rte_iova_t buf_iova;

		/*
		* Next 8 bytes are initialised on Rx descriptor rearm,
		* or on Rx when pulling packet from descriptor.
		*/
		union {
			uint64_t rearm_data[1];
			struct {
				uint16_t data_off;

				/**
				* Reference counter. Its size should at least equal to the size
				* of port field (16 bits), to support zero-copy broadcast.
				* It should only be accessed using the following functions:
				* rte_mbuf_refcnt_update(), rte_mbuf_refcnt_read(), and
				* rte_mbuf_refcnt_set(). The functionality of these functions (atomic,
				* or non-atomic) is controlled by the RTE_MBUF_REFCNT_ATOMIC flag.
				*/
				uint16_t refcnt;

				/**
				* Number of segments. Only valid for the first segment of an mbuf
				* chain.
				*/
				uint16_t nb_segs;

				/** Input port (16 bits to support more than 256 virtual ports).
				* The event eth Tx adapter uses this field to specify the output port.
				*/
				uint16_t port;
			};
		};

		uint64_t ol_flags;        /**< Offload features. */

		/* Remaining 24 bytes are set on Rx when pulling packet from descriptor. */
		union {
			/* void * type of the array elements is retained for driver compatibility. */
			void *rx_descriptor_fields1[24 / sizeof(void *)];
			struct {
				/*
				* The packet type, which is the combination of outer/inner L2, L3, L4
				* and tunnel types. The packet_type is about data really present in the
				* mbuf. Example: if vlan stripping is enabled, a received vlan packet
				* would have RTE_PTYPE_L2_ETHER and not RTE_PTYPE_L2_VLAN because the
				* vlan is stripped from the data.
				*/
				union {
					uint32_t packet_type; /**< L2/L3/L4 and tunnel information. */
					struct {
						uint8_t l2_type:4;   /**< (Outer) L2 type. */
						uint8_t l3_type:4;   /**< (Outer) L3 type. */
						uint8_t l4_type:4;   /**< (Outer) L4 type. */
						uint8_t tun_type:4;  /**< Tunnel type. */
						union {
							uint8_t inner_esp_next_proto;
							/**< ESP next protocol type, valid if
							* RTE_PTYPE_TUNNEL_ESP tunnel type is set
							* on both Tx and Rx.
							*/
							struct {
								uint8_t inner_l2_type:4;
								/**< Inner L2 type. */
								uint8_t inner_l3_type:4;
								/**< Inner L3 type. */
							};
						};
						uint8_t inner_l4_type:4; /**< Inner L4 type. */
					};
				};

				uint32_t pkt_len;         /**< Total pkt len: sum of all segments. */
				uint16_t data_len;        /**< Amount of data in segment buffer. */
				/** VLAN TCI (CPU order), valid if RTE_MBUF_F_RX_VLAN is set. */
				uint16_t vlan_tci;

				union {
					union {
						uint32_t rss;     /**< RSS hash result if RSS enabled */
						struct {
							union {
								struct {
									uint16_t hash;
									uint16_t id;
								};
								uint32_t lo;
								/**< Second 4 flexible bytes */
							};
							uint32_t hi;
							/**< First 4 flexible bytes or FD ID, dependent
							* on RTE_MBUF_F_RX_FDIR_* flag in ol_flags.
							*/
						} fdir;	/**< Filter identifier if FDIR enabled */
						struct rte_mbuf_sched sched;
						/**< Hierarchical scheduler : 8 bytes */
						struct {
							uint32_t reserved1;
							uint16_t reserved2;
							uint16_t txq;
							/**< The event eth Tx adapter uses this field
							* to store Tx queue id.
							* @see rte_event_eth_tx_adapter_txq_set()
							*/
						} txadapter; /**< Eventdev ethdev Tx adapter */
						uint32_t usr;
						/**< User defined tags. See rte_distributor_process() */
					} hash;                   /**< hash information */
				};

				/** Outer VLAN TCI (CPU order), valid if RTE_MBUF_F_RX_QINQ is set. */
				uint16_t vlan_tci_outer;

				uint16_t buf_len;         /**< Length of segment buffer. */
			};
		};

		struct rte_mempool *pool; /**< Pool from which mbuf was allocated. */

		/*
		* Second cache line - fields only used in slow path or on Tx.
		* In special cases, some of these fields are also set on Rx,
		* most notably the 'next' field is set on Rx scattered packets.
		*/

		/**
		* Next segment of scattered packet. Must be NULL in the last
		* segment or in case of non-segmented packet.
		* Starts the second cache line (offset 64, alignas(RTE_CACHE_LINE_MIN_SIZE) in C).
		*/
		struct rte_mbuf *next;

		/* fields to support TX offloads */
		union {
			uint64_t tx_offload;       /**< combined for easy fetch */
			/* The C header overlays bit fields l2_len:7, l3_len:9, l4_len:8, tso_segsz:16,
			 * outer_l3_len:9, outer_l2_len:7 here. LuaJIT has no 64-bit bit fields,
			 * so they are packed by hand (see packet.lua: l2Len + l3Len * 128). */
		};

		/** Shared data for external buffer attached to mbuf. See
		* rte_pktmbuf_attach_extbuf().
		*/
		struct rte_mbuf_ext_shared_info *shinfo;

		/** Size of the application private data. In case of an indirect
		* mbuf, it stores the direct mbuf private data size.
		*/
		uint16_t priv_size;

		/** Timesync flags for use with IEEE1588. */
		uint16_t timesync;

		uint32_t dynfield1[9]; /**< Reserved for dynamic fields. */
	} __attribute__((aligned(64)));


	// device status/info
	struct rte_eth_link {
		union {
			uint64_t val64; /**< used for atomic64 read/write */
			struct {
				uint32_t link_speed;
				uint16_t link_duplex: 1;
				uint16_t link_autoneg: 1;
				uint16_t link_status: 1;
				uint16_t link_connector : 6;
			};
		};
	};

	struct rte_eth_desc_lim {
		uint16_t nb_max;   
		uint16_t nb_min;   
		uint16_t nb_align;
		uint16_t nb_seg_max;
		uint16_t nb_mtu_seg_max; 
	};
	struct rte_eth_thresh {
		uint8_t pthresh; 
		uint8_t hthresh; 
		uint8_t wthresh; 
	};
	struct rte_eth_switch_info {
		const char *name;	/**< switch name */
		uint16_t domain_id;	/**< switch domain id */
		uint16_t port_id;
		uint16_t rx_domain;
	};
	struct rte_eth_dev_portconf {
		uint16_t burst_size; /**< Device-preferred burst size */
		uint16_t ring_size; /**< Device-preferred size of queue rings */
		uint16_t nb_queues; /**< Device-preferred number of queues */
	};
	struct rte_eth_rxconf {
		struct rte_eth_thresh rx_thresh; /**< Rx ring threshold registers. */
		uint16_t rx_free_thresh; /**< Drives the freeing of Rx descriptors. */
		uint8_t rx_drop_en; /**< Drop packets if no descriptors are available. */
		uint8_t rx_deferred_start; /**< Do not start queue with rte_eth_dev_start(). */
		uint16_t rx_nseg; /**< Number of descriptions in rx_seg array. */
		/**
		 * Share group index in Rx domain and switch domain.
		 * Non-zero value to enable Rx queue share, zero value disable share.
		 * PMD is responsible for Rx queue consistency checks to avoid member
		 * port's configuration contradict to each other.
		 */
		uint16_t share_group;
		uint16_t share_qid; /**< Shared Rx queue ID in group */
		
		/**
			* Per-queue Rx offloads to be set using RTE_ETH_RX_OFFLOAD_* flags.
			* Only offloads set on rx_queue_offload_capa or rx_offload_capa
			* fields on rte_eth_dev_info structure are allowed to be set.
			*/
		uint64_t offloads;
		/**
			* Points to the array of segment descriptions for an entire packet.
			* Array elements are properties for consecutive Rx segments.
			*
			* The supported capabilities of receiving segmentation is reported
			* in rte_eth_dev_info.rx_seg_capa field.
			*/
		union rte_eth_rxseg *rx_seg;

		struct rte_mempool **rx_mempools;
		uint16_t rx_nmempool; /** < Number of Rx mempools */

		uint64_t reserved_64s[2]; /**< Reserved for future fields */
		void *reserved_ptrs[2];   /**< Reserved for future fields */
	};

	struct rte_eth_txconf {
		struct rte_eth_thresh tx_thresh; /**< Tx ring threshold registers. */
		uint16_t tx_rs_thresh; /**< Drives the setting of RS bit on TXDs. */
		uint16_t tx_free_thresh; /**< Start freeing Tx buffers if there are
						less free descriptors than this value. */

		uint8_t tx_deferred_start; /**< Do not start queue with rte_eth_dev_start(). */
		/**
			* Per-queue Tx offloads to be set  using RTE_ETH_TX_OFFLOAD_* flags.
			* Only offloads set on tx_queue_offload_capa or tx_offload_capa
			* fields on rte_eth_dev_info structure are allowed to be set.
			*/
		uint64_t offloads;

		uint64_t reserved_64s[2]; /**< Reserved for future fields */
		void *reserved_ptrs[2];   /**< Reserved for future fields */
	};

	struct rte_eth_rxseg_capa {
		__extension__
		uint32_t multi_pools:1; /**< Supports receiving to multiple pools.*/
		uint32_t offset_allowed:1; /**< Supports buffer offsets. */
		uint32_t offset_align_log2:4; /**< Required offset alignment. */
		uint32_t selective_rx:1; /**< Supports discarding segment. */
		uint16_t max_nseg; /**< Maximum amount of segments to split. */
		uint16_t reserved; /**< Reserved field. */
	};

	struct rte_eth_dev_info {
		struct rte_device *device; /**< Generic device information */
		const char *driver_name; /**< Device Driver name. */
		unsigned int if_index; /**< Index to bound host interface, or 0 if none.
			Use if_indextoname() to translate into an interface name. */
		uint16_t min_mtu;	/**< Minimum MTU allowed */
		uint16_t max_mtu;	/**< Maximum MTU allowed */
		const uint32_t *dev_flags; /**< Device flags */
		/** Minimum Rx buffer size per descriptor supported by HW. */
		uint32_t min_rx_bufsize;
		/**
		* Maximum Rx buffer size per descriptor supported by HW.
		* The value is not enforced, information only to application to
		* optimize mbuf size.
		* Its value is UINT32_MAX when not specified by the driver.
		*/
		uint32_t max_rx_bufsize;
		uint32_t max_rx_pktlen; /**< Maximum configurable length of Rx pkt. */
		/** Maximum configurable size of LRO aggregated packet. */
		uint32_t max_lro_pkt_size;
		uint16_t max_rx_queues; /**< Maximum number of Rx queues. */
		uint16_t max_tx_queues; /**< Maximum number of Tx queues. */
		uint32_t max_mac_addrs; /**< Maximum number of MAC addresses. */
		/** Maximum number of hash MAC addresses for MTA and UTA. */
		uint32_t max_hash_mac_addrs;
		uint16_t max_vfs; /**< Maximum number of VFs. */
		uint16_t max_vmdq_pools; /**< Maximum number of VMDq pools. */
		struct rte_eth_rxseg_capa rx_seg_capa; /**< Segmentation capability.*/
		/** All Rx offload capabilities including all per-queue ones */
		uint64_t rx_offload_capa;
		/** All Tx offload capabilities including all per-queue ones */
		uint64_t tx_offload_capa;
		/** Device per-queue Rx offload capabilities. */
		uint64_t rx_queue_offload_capa;
		/** Device per-queue Tx offload capabilities. */
		uint64_t tx_queue_offload_capa;
		/** Device redirection table size, the total number of entries. */
		uint16_t reta_size;
		uint8_t hash_key_size; /**< Hash key size in bytes */
		uint32_t rss_algo_capa; /** RSS hash algorithms capabilities */
		/** Bit mask of RSS offloads, the bit offset also means flow type */
		uint64_t flow_type_rss_offloads;
		struct rte_eth_rxconf default_rxconf; /**< Default Rx configuration */
		struct rte_eth_txconf default_txconf; /**< Default Tx configuration */
		uint16_t vmdq_queue_base; /**< First queue ID for VMDq pools. */
		uint16_t vmdq_queue_num;  /**< Queue number for VMDq pools. */
		uint16_t vmdq_pool_base;  /**< First ID of VMDq pools. */
		struct rte_eth_desc_lim rx_desc_lim;  /**< Rx descriptors limits */
		struct rte_eth_desc_lim tx_desc_lim;  /**< Tx descriptors limits */
		uint32_t speed_capa;  /**< Supported speeds bitmap (RTE_ETH_LINK_SPEED_). */
		/** Configured number of Rx/Tx queues */
		uint16_t nb_rx_queues; /**< Number of Rx queues. */
		uint16_t nb_tx_queues; /**< Number of Tx queues. */
		/**
		* Maximum number of Rx mempools supported per Rx queue.
		*
		* Value greater than 0 means that the driver supports Rx queue
		* mempools specification via rx_conf->rx_mempools.
		*/
		uint16_t max_rx_mempools;
		/** Rx parameter recommendations */
		struct rte_eth_dev_portconf default_rxportconf;
		/** Tx parameter recommendations */
		struct rte_eth_dev_portconf default_txportconf;
		/** Generic device capabilities (RTE_ETH_DEV_CAPA_). */
		uint64_t dev_capa;
		/**
			* Switching information for ports on a device with a
			* embedded managed interconnect/switch.
			*/
		struct rte_eth_switch_info switch_info;
		/** Supported error handling mode. */
		enum rte_eth_err_handle_mode err_handle_mode;

		uint64_t reserved_64s[2]; /**< Reserved for future fields */
		void *reserved_ptrs[2];   /**< Reserved for future fields */
	};

	struct libmoon_device_config {
		uint32_t port;
		struct mempool** mempools;
		uint16_t rx_queues;
		uint16_t tx_queues;
		uint16_t rx_descs;
		uint16_t tx_descs;
		uint8_t drop_enable;
		uint8_t enable_rss;
		uint8_t disable_offloads;
		uint8_t strip_vlan;
		uint32_t rss_mask;
		uint8_t enable_rss_symm;
	};
]]

-- dpdk functions and wrappers
ffi.cdef[[
	// eal init
	int rte_eal_init(int argc, const char* argv[]);

	// eal exit
	int rte_eal_cleanup();
	
	// cpu core management
	int rte_eal_get_lcore_state(int core);
	enum rte_lcore_state_t rte_eal_get_lcore_state(unsigned int slave_id);
	int rte_eal_wait_lcore(unsigned int slave_id);
	uint32_t rte_lcore_to_socket_id_export(uint32_t lcore_id);
	uint32_t get_current_core();
	uint32_t get_current_socket();

	// memory
	struct mempool* init_mem(uint32_t nb_mbuf, uint32_t sock, uint32_t mbuf_size);
	struct rte_mbuf* rte_pktmbuf_alloc_export(struct mempool* mp);
	void alloc_mbufs(struct mempool* mp, struct rte_mbuf* bufs[], uint32_t len, uint16_t pkt_len);
	void rte_pktmbuf_free_export(struct rte_mbuf* m);
	uint16_t rte_mbuf_refcnt_read_export(struct rte_mbuf* m);
	uint16_t rte_mbuf_refcnt_update_export(struct rte_mbuf* m, int16_t value);
	char *rte_pktmbuf_adj_export(struct rte_mbuf *m, uint16_t len);
	int rte_pktmbuf_trim_export(struct rte_mbuf *m, uint16_t len);

	// devices
	int rte_pci_probe();
	int rte_eth_dev_count_avail();
	uint64_t dpdk_get_mac_addr(int port, char* buf);
	int rte_eth_link_get(uint8_t port, struct rte_eth_link* link);
	int rte_eth_link_get_nowait(uint8_t port, struct rte_eth_link* link);
	int dpdk_configure_device(struct libmoon_device_config*);
	void get_mac_addr(int port, char* buf);
	uint32_t dpdk_get_pci_id(uint8_t port);
	uint32_t read_reg32(uint8_t port, uint32_t reg);
	uint64_t read_reg64(uint8_t port, uint32_t reg);
	void write_reg32(uint8_t port, uint32_t reg, uint32_t val);
	void write_reg64(uint8_t port, uint32_t reg, uint64_t val);
	int rte_eth_promiscuous_enable(uint8_t port);
	int rte_eth_promiscuous_disable(uint8_t port);
	uint8_t dpdk_get_socket(uint8_t port);
	void* dpdk_get_eth_dev(int port);
	void* dpdk_get_i40e_dev(int port);
	int dpdk_get_i40e_hw_port(int port);
	int dpdk_get_i40e_vsi_seid(int port);
	void* dpdk_get_ice_dev(int port);
	void* dpdk_get_ice_dev_hw_addr(int port);
	void ice_init_timer(int port);
	uint8_t dpdk_get_pci_function(uint8_t port);
	int dpdk_get_max_ports();
	int rte_eth_dev_mac_addr_add(uint8_t port, void* mac, uint32_t pool);
	int rte_eth_dev_mac_addr_remove(uint8_t port, void* mac);
	int rte_eth_macaddr_get(uint16_t port_id, struct ether_addr* mac_addr);
	int rte_eth_set_queue_rate_limit(uint16_t port_id, uint16_t queue_idx, uint16_t tx_rate);
	void rte_eth_dev_info_get(uint16_t port_id, struct rte_eth_dev_info* info);
	void rte_eth_dev_stop(uint16_t port_id);
	int rte_eth_dev_fw_version_get(uint16_t port_id, char* fw_version, size_t fw_size);
	void fdir_get_infos(uint16_t port_id);

	// rx & tx
	uint16_t rte_eth_rx_burst_export(uint16_t port_id, uint16_t queue_id, struct rte_mbuf** rx_pkts, uint16_t nb_pkts);
	uint16_t rte_eth_tx_burst_export(uint16_t port_id, uint16_t queue_id, struct rte_mbuf** tx_pkts, uint16_t nb_pkts);
	uint16_t rte_eth_tx_prepare_export(uint16_t port_id, uint16_t queue_id, struct rte_mbuf** tx_pkts, uint16_t nb_pkts);
	int rte_eth_dev_tx_queue_start(uint16_t port_id, uint16_t rx_queue_id);
	int rte_eth_dev_tx_queue_stop(uint16_t port_id, uint16_t rx_queue_id);
	void dpdk_send_all_packets(uint16_t port_id, uint16_t queue_id, struct rte_mbuf** pkts, uint16_t num_pkts);
	void dpdk_send_single_packet(uint16_t port_id, uint16_t queue_id, struct rte_mbuf* pkt);
	uint16_t dpdk_try_send_single_packet(uint16_t port_id, uint16_t queue_id, struct rte_mbuf* pkt);
	int rte_vect_set_max_simd_bitwidth(uint16_t bitwidth);

	// stats
	int rte_eth_stats_get(uint8_t port_id, void* stats);
	
	// checksum offloading
	void calc_ipv4_pseudo_header_checksum(void* data, int offset);
	void calc_ipv4_pseudo_header_checksums(struct rte_mbuf** pkts, uint16_t num_pkts, int offset);
	void calc_ipv6_pseudo_header_checksum(void* data, int offset);
	void calc_ipv6_pseudo_header_checksums(struct rte_mbuf** pkts, uint16_t num_pkts, int offset);

	// timers
	void rte_delay_ms_export(uint32_t ms);
	void rte_delay_us_export(uint32_t us);
	uint64_t read_rdtsc();
	uint64_t rte_get_tsc_hz();

	// lifecycle
	uint8_t is_running(uint32_t extra_time);
	void set_runtime(uint32_t ms);

	// timestamping
	uint16_t dpdk_receive_with_timestamps_software(uint16_t port_id, uint16_t queue_id, struct rte_mbuf** rx_pkts, uint16_t nb_pkts);
	int rte_eth_timesync_enable(uint16_t port_id);
	int rte_eth_timesync_read_tx_timestamp(uint16_t port_id, struct timespec* timestamp);
	int rte_eth_timesync_read_rx_timestamp(uint16_t port_id, struct timespec* timestamp, uint32_t timesync);
	int rte_eth_timesync_read_time(uint16_t port_id, struct timespec* time);
	int rte_eth_timesync_write_time(uint16_t port_id, struct timespec* timestamp);
	void libmoon_sync_clocks(uint8_t port1, uint8_t port2, uint32_t timl, uint32_t timh, uint32_t adjl, uint32_t adjh);
	
	// timestamping dynfield
	uint64_t get_timestamp_dynfield(struct rte_mbuf *m);
	void set_timestamp_dynfield(struct rte_mbuf *m, uint64_t timestamp);
	void init_timestamp_dynfield_offset();

	// e810 timestamping
	void ice_reset_timer(int port);
	uint64_t ice_read_current_timer(int port);
	void ice_take_timer_ownership(int port);

	int filterUdpTimestamps(int dev, int queueID, struct rte_flow_error* error);

	// ice bw limiting
	void ice_set_q_bw_limit(int port, int queue, uint32_t bw);
	void ice_set_bw_limit(int port, uint32_t bw);
	void ice_tx_sched_set_pps_queue(int port, int queue, bool pps);
	void ice_tx_sched_set_pps_port(int port, bool pps);

	// debugging
	void libmoon_ixgbe_print_timecounter_mask(uint8_t port);

	// i40e link status workaround for intel x710/x557 NICs
	void i40e_get_link_status_workaround(int port, struct rte_eth_link* link);
]]

return ffi.C

