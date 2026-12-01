const std = @import("std");
const builtin = @import("builtin");
const sdf = @import("sdf.zig");
const Allocator = std.mem.Allocator;

comptime {
    if (@sizeOf(usize) != 8) {
        // Why do we only support 64-bit?
        // The main problem is this file, where we serialise C structs
        // into binary for consumption by runtime programs. The problem
        // is that any implicit padding which exists will be different on 64-bit
        // vs 32-bit.
        // To allow 32-bit builds, this problem should be solved.
        @compileError("only 64-bit targets are supported");
    }
}

const MAGIC_START: [4]u8 = .{ 's', 'D', 'D', 'F' };
const LIONS_MAGIC_START: [7]u8 = .{ 'L', 'i', 'o', 'n', 's', 'O', 'S' };

/// Only emit JSON versions of the serialised configuration data
/// in debug mode.
pub const emit_json = builtin.mode == .Debug;

pub const Resources = struct {
    /// Provides information to a component about a memory region that is mapped into its address space
    pub const Region = extern struct {
        pub fn create(vaddr: u64, size: u64) Region {
            return .{
                .vaddr = vaddr,
                .size = size,
            };
        }

        pub fn createFromMap(map: sdf.SystemDescription.Map) Region {
            return create(map.vaddr, map.mr.size);
        }

        vaddr: u64,
        size: u64,
    };

    /// Resources to be injected into the driver, need to match with code definition.
    pub const Device = extern struct {
        pub const MaxRegions = 64;
        pub const MaxIrqs = 64;

        const MAGIC: [5]u8 = MAGIC_START ++ .{0x1};

        pub const Region = extern struct {
            region: Resources.Region,
            io_addr: u64,

            pub fn create(vaddr: u64, size: u64, io_addr: u64) Device.Region {
                return .{
                    .region = Resources.Region.create(vaddr, size),
                    .io_addr = io_addr,
                };
            }

            pub fn createFromMap(map: sdf.SystemDescription.Map) Device.Region {
                std.debug.assert(map.mr.paddr != null);
                return create(map.vaddr, map.mr.size, map.mr.paddr.?);
            }
        };

        pub const Irq = extern struct {
            id: u8,
        };

        magic: [5]u8 = MAGIC,
        num_regions: u8,
        num_irqs: u8,
        regions: [MaxRegions]Device.Region,
        irqs: [MaxIrqs]Irq,
    };

    // For all sDDF devices classes, let's just make them have 64 clients.
    const MAX_NUM_CLIENTS: usize = 64;

    pub const Blk = struct {
        const MAGIC: [5]u8 = MAGIC_START ++ .{0x2};

        pub const Connection = extern struct {
            storage_info: Region,
            req_queue: Region,
            resp_queue: Region,
            num_buffers: u16,
            id: u8,
        };

        pub const Client = extern struct {
            magic: [5]u8 = MAGIC,
            virt: Connection,
            data: Region,
        };

        pub const Virt = extern struct {
            pub fn create(driver: Virt.Driver, clients: []const Virt.Client) Virt {
                var clients_array = std.mem.zeroes([MAX_NUM_CLIENTS]Virt.Client);
                for (clients, 0..) |client, i| {
                    clients_array[i] = client;
                }
                return .{
                    .num_clients = clients.len,
                    .driver = driver,
                    .clients = clients_array,
                };
            }

            pub const Client = extern struct {
                conn: Connection,
                data: Device.Region,
                partition: u32,
            };

            pub const Driver = extern struct {
                conn: Connection,
                data: Device.Region,
            };

            magic: [5]u8 = MAGIC,
            num_clients: u64,
            driver: Virt.Driver,
            clients: [MAX_NUM_CLIENTS]Virt.Client,
        };

        pub const Driver = extern struct {
            magic: [5]u8 = MAGIC,
            virt: Connection,
        };
    };

    pub const Serial = struct {
        const MAGIC: [5]u8 = MAGIC_START ++ .{0x3};

        pub const Connection = extern struct {
            queue: Region,
            data: Region,
            id: u8,
        };

        pub const Driver = extern struct {
            magic: [5]u8 = MAGIC,
            rx: Connection,
            tx: Connection,
            default_baud: u64,
            rx_enabled: u8,
        };

        pub const VirtRx = extern struct {
            magic: [5]u8 = MAGIC,
            driver: Connection,
            clients: [MAX_NUM_CLIENTS]Connection,
            num_clients: u8,
            switch_char: u8,
            terminate_num_char: u8,
        };

        pub const VirtTx = extern struct {
            pub const MAX_NAME_LEN = 64;
            pub const MAX_BEGIN_STR_LEN = 128;

            pub const VirtTxClient = extern struct {
                conn: Connection,
                name: [MAX_NAME_LEN]u8,
            };

            magic: [5]u8 = MAGIC,
            driver: Connection,
            clients: [MAX_NUM_CLIENTS]VirtTxClient,
            num_clients: u8,
            begin_str: [MAX_BEGIN_STR_LEN]u8,
            enable_colour: u8,
            enable_rx: u8,
        };

        pub const Client = extern struct {
            magic: [5]u8 = MAGIC,
            rx: Connection,
            tx: Connection,
        };
    };

    pub const I2c = struct {
        const MAGIC: [5]u8 = MAGIC_START ++ .{0x4};

        // SDDF Queue connection between PDs
        pub const Connection = extern struct {
            req_queue: Region,
            resp_queue: Region,
            num_buffers: u16,
            id: u8,
        };

        pub const Virt = extern struct {
            pub const Client = extern struct {
                conn: Connection,
                data_size: usize,
                driver_data_vaddr: u64, // vaddr as mapped into driver
                client_data_vaddr: u64,
            };

            magic: [5]u8 = MAGIC,
            num_clients: u64,
            driver: Connection,
            clients: [MAX_NUM_CLIENTS]Virt.Client,
        };

        pub const Driver = extern struct {
            magic: [5]u8 = MAGIC,
            virt: Connection,
        };

        pub const Client = extern struct {
            magic: [5]u8 = MAGIC,
            virt: Connection,
            data: Region,
        };
    };

    pub const Net = struct {
        const MAGIC: [5]u8 = MAGIC_START ++ .{0x5};

        pub const Connection = extern struct {
            free_queue: Region,
            active_queue: Region,
            num_buffers: u16,
            id: u8,
        };

        pub const Driver = extern struct {
            magic: [5]u8 = MAGIC,
            virt_rx: Connection,
            virt_tx: Connection,
        };

        pub const VirtRx = extern struct {
            pub const VirtRxClient = extern struct {
                conn: Connection,
                mac_addrs: [6 * MAX_NUM_CLIENTS]u8,
                num_macs: u8,
            };

            magic: [5]u8 = MAGIC,
            driver: Connection,
            data_region: Device.Region,
            buffer_metadata: Region,
            clients: [MAX_NUM_CLIENTS]VirtRxClient,
            num_clients: u8,
        };

        pub const VirtTx = extern struct {
            pub const VirtTxDataRegion = extern struct {
                data: Device.Region,
                num_buffers: u32,
            };

            pub const VirtTxClient = extern struct {
                conn: Connection,
                regions: [MAX_NUM_CLIENTS]VirtTxDataRegion,
                num_regions: u8,
            };

            magic: [5]u8 = MAGIC,
            driver: Connection,
            clients: [MAX_NUM_CLIENTS]VirtTxClient,
            num_clients: u8,
        };

        pub const Copy = extern struct {
            magic: [5]u8 = MAGIC,
            rx: Connection,
            rx_data: [MAX_NUM_CLIENTS]Region,
            client: Connection,
            client_data: Region,
        };

        pub const Client = extern struct {
            magic: [5]u8 = MAGIC,
            rx: Connection,
            rx_data: Region,
            tx: Connection,
            tx_data: Region,
            mac_addr: [6]u8,
        };

        pub const VSwitch = extern struct {
            pub const VSwitchPort = extern struct {
                rx: Connection,
                tx: Connection,
                tx_data: Region,
                mac_addr: [6]u8,
                acl: u64,
            };
            magic: [5]u8 = MAGIC,
            ports: [MAX_NUM_CLIENTS]VSwitchPort,
            num_ports: u8,
            buffer_metadata: Region,
        };
    };

    pub const Timer = struct {
        const MAGIC: [5]u8 = MAGIC_START ++ .{0x6};

        pub const Client = extern struct {
            magic: [5]u8 = MAGIC,
            driver_id: u8,
        };
    };

    pub const Gpu = struct {
        const MAGIC: [5]u8 = MAGIC_START ++ .{0x7};

        pub const Connection = extern struct {
            events: Region,
            req_queue: Region,
            resp_queue: Region,
            num_buffers: u16,
            id: u8,
        };

        pub const Client = extern struct {
            magic: [5]u8 = MAGIC,
            virt: Connection,
            data: Region,
        };

        pub const Virt = extern struct {
            pub fn create(driver: Virt.Driver, clients: []const Virt.Client) Virt {
                var clients_array = std.mem.zeroes([MAX_NUM_CLIENTS]Virt.Client);
                for (clients, 0..) |client, i| {
                    clients_array[i] = client;
                }
                return .{
                    .num_clients = clients.len,
                    .driver = driver,
                    .clients = clients_array,
                };
            }

            pub const Client = extern struct {
                conn: Connection,
                data: Device.Region,
            };

            pub const Driver = extern struct {
                conn: Connection,
                data: Device.Region,
            };

            magic: [5]u8 = MAGIC,
            num_clients: u64,
            driver: Virt.Driver,
            clients: [MAX_NUM_CLIENTS]Virt.Client,
        };

        pub const Driver = extern struct {
            magic: [5]u8 = MAGIC,
            virt: Connection,
            data: Region,
        };
    };

    pub const Gpio = struct {
        const MAGIC: [5]u8 = MAGIC_START ++ .{0x8};
        const MAX_CHANNELS = 62;

        pub const Client = extern struct {
            magic: [5]u8 = MAGIC,
            num_driver_channel_ids: u8,
            driver_channel_ids: [MAX_CHANNELS]u8,
        };
    };

    pub const Fs = extern struct {
        const MAGIC: [8]u8 = LIONS_MAGIC_START ++ .{0x1};

        pub const Connection = extern struct {
            command_queue: Region,
            completion_queue: Region,
            share: Region,
            queue_len: u16,
            id: u8,
        };

        pub const Server = extern struct {
            magic: [8]u8 = MAGIC,
            client: Connection,
        };

        pub const Client = extern struct {
            magic: [8]u8 = MAGIC,
            server: Connection,
        };
    };

    pub const Pager = extern struct {
        const MAGIC: [8]u8 = LIONS_MAGIC_START ++ .{0x3};
        /// Must match PAGER_MAX_CLIENTS in lions/pager/config.h, and MAX_FAULT_CLIENTS
        /// in the Microkit tool's capdl builder, which sizes the `vspaces` symbol.
        pub const MaxClients = 10;

        /// A CNode the pager was given a cap to, in a slot of its root CSpace.
        pub const CNode = extern struct {
            slot: u8,
            size_bits: u8,
        };

        pub const MaxConnRegions = 3;
        pub const MaxClientConns = 4;
        pub const MaxSpares = 32;

        /// A connection a client has, which a process forked from it gets its own copy of.
        /// Must match pager_conn_template_t.
        pub const ConnTemplate = extern struct {
            /// Pager.ConnKind
            kind: u8,
            /// The channel the client, and every process forked from it, signals the peer on.
            client_id: u8,
            num_regions: u8,
            /// Where the client maps the connection's regions, in config order.
            regions: [MaxConnRegions]Region,
        };

        /// A connection the peer was configured with that no PD is on the other end of,
        /// for the pager to hand to a forked process. Must match pager_spare_conn_t.
        pub const SpareConn = extern struct {
            kind: u8,
            peer: u8,
            peer_id: u8,
            num_regions: u8,
            mac_addr: [6]u8,
            frames: [MaxConnRegions]u32,
            num_frames: [MaxConnRegions]u32,
        };

        pub const ClientConnection = extern struct {
            /// PPC channel, pager end
            id: u8,
            /// What the pager's fault() entry point receives for this client
            fault_id: u8,
            /// PPC channel, client end. A process forked from this client runs the same
            /// ELF, so this is the slot of its own CSpace its libc PPCs the pager on.
            client_id: u8,
            /// Scheduling parameters a forked process inherits from this client.
            priority: u8,
            mmap_base: u64,
            brk_base: u64,
            /// In microseconds, as the SDF gives them.
            budget: u64,
            period: u64,
            num_conns: u8,
            conns: [MaxClientConns]ConnTemplate,
        };

        pub const Server = extern struct {
            magic: [8]u8 = MAGIC,
            /// Scratch memory the pager carves folio metadata and shadow page tables from
            memory: Region,
            /// capDL bootinfo describing the untypeds left after system initialisation
            bootinfo: Region,
            untypeds: CNode,
            frames: CNode,
            paging_structures: CNode,
            zero_page_copies: CNode,
            process_cspaces: CNode,
            elf_caps: CNode,
            frame_copies: CNode,
            pager_caps: CNode,
            /// Frame caps of every spare connection's regions.
            connection_frames: CNode,
            sched_control: u8,
            num_clients: u8,
            clients: [MaxClients]ClientConnection,
            num_peers: u8,
            num_spares: u8,
            spares: [MaxSpares]SpareConn,
        };

        pub const Client = extern struct {
            magic: [8]u8 = MAGIC,
            /// PPC channel to the pager
            id: u8,
            mmap_base: u64,
            brk_base: u64,
        };

        comptime {
            const expect = struct {
                fn size(comptime T: type, comptime n: usize) void {
                    if (@sizeOf(T) != n) {
                        @compileError(std.fmt.comptimePrint(
                            "@sizeOf({s}) is {d}, lions/pager/config.h says {d}",
                            .{ @typeName(T), @sizeOf(T), n },
                        ));
                    }
                }
            };
            expect.size(ConnTemplate, 56);
            expect.size(SpareConn, 36);
            expect.size(ClientConnection, 272);
            expect.size(Server, 3944);
            expect.size(Client, 32);
            std.debug.assert(@offsetOf(Server, "num_clients") == 59);
            std.debug.assert(@offsetOf(Server, "clients") == 64);
            std.debug.assert(@offsetOf(Server, "num_spares") == 2785);
        }
    };

    pub const Nfs = extern struct {
        const MAGIC: [8]u8 = LIONS_MAGIC_START ++ .{0x2};
        pub const MaxServerUrlLen = 4096;
        pub const MaxExportPathLen = 4096;

        magic: [8]u8 = MAGIC,
        server: [MaxServerUrlLen]u8,
        export_path: [MaxExportPathLen]u8,
    };

    pub const Lib = struct {
        pub const SddfLwip = extern struct {
            const MAGIC: [5]u8 = MAGIC_START ++ .{0x8};

            magic: [5]u8 = MAGIC,
            pbuf_pool: Region,
            num_pbufs: u64,
        };
    };
};

pub fn serialize(allocator: Allocator, s: anytype, prefix: []const u8, path: []const u8) !void {
    const bytes = std.mem.asBytes(&s);
    const full_path = try std.fs.path.join(allocator, &.{ prefix, path });
    const full_path_data = try std.fmt.allocPrint(allocator, "{s}.data", .{full_path});
    const full_path_json = try std.fmt.allocPrint(allocator, "{s}.json", .{full_path});

    const serialize_file = try std.fs.cwd().createFile(full_path_data, .{});
    defer serialize_file.close();
    try serialize_file.writeAll(bytes);

    if (emit_json) {
        const json_file = try std.fs.cwd().createFile(full_path_json, .{});
        defer json_file.close();

        var buf: [1024]u8 = undefined;
        var writer = json_file.writer(&buf);
        var stringify: std.json.Stringify = .{ .writer = &writer.interface, .options = .{ .whitespace = .indent_4 } };
        try stringify.write(s);
        try writer.end();
    }
}
