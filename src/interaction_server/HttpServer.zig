//! Server which listens for Discord Interactions.
//! The pointer to this struct must remain stable.

const std = @import("std");

const logger = @import("shared").logger;
const Server = @This();
const InteractionRequest = @import("./InteractionRequest.zig");
const verify = @import("./verify.zig");

application_public_key: std.crypto.sign.Ed25519.PublicKey,
gpa: std.mem.Allocator,
net_server: std.Io.net.Server,
group: std.Io.Group,
queue: std.Io.Queue(InteractionRequest),

const application_public_key_bytes_len = std.crypto.sign.Ed25519.PublicKey.encoded_length;
const application_public_key_hex_len = application_public_key_bytes_len * 2; // requires 2 hex digits to represent 1 byte

pub fn init(self: *Server, gpa: std.mem.Allocator, io: std.Io, address: std.Io.net.IpAddress, application_public_key_hex: [application_public_key_hex_len]u8) !void {
    const net_server = try address.listen(io, .{ .reuse_address = true });
    var application_public_key_bytes: [application_public_key_bytes_len]u8 = undefined;
    const slice = std.fmt.hexToBytes(&application_public_key_bytes, &application_public_key_hex) catch {
        std.debug.panic("application public key should be valid hexadecimal: {q}", .{application_public_key_hex});
    };
    std.debug.assert(slice.len == application_public_key_bytes_len);

    const application_public_key = std.crypto.sign.Ed25519.PublicKey.fromBytes(application_public_key_bytes) catch {
        std.debug.panic("application public key is not a valid ed25519 public key: {q}", .{application_public_key_hex});
    };

    self.* = .{
        .application_public_key = application_public_key,
        .gpa = gpa,
        .net_server = net_server,
        .group = .init,
        .queue = .init(&.{}),
    };

    try self.group.concurrent(io, acceptLoop, .{ self, io });
}

pub fn deinit(self: *Server, io: std.Io) void {
    self.queue.close(io);
    while (self.queue.getOne(io)) |req| {
        req.deinit(self.gpa);
    } else |_| {}
    self.group.cancel(io);
    self.net_server.deinit(io);
}

pub const Connection = struct {
    stream: std.Io.net.Stream,
    reader_buf: [1000]u8,
    writer_buf: [1000]u8,
    reader: std.Io.net.Stream.Reader,
    writer: std.Io.net.Stream.Writer,
    server: std.http.Server,

    pub fn init(self: *Connection, io: std.Io, stream: std.Io.net.Stream) void {
        self.reader = .init(stream, io, &self.reader_buf);
        self.writer = .init(stream, io, &self.writer_buf);
        self.server = .init(&self.reader.interface, &self.writer.interface);
    }

    pub fn close(self: *Connection, io: std.Io) void {
        self.stream.close(io);
    }

    const ReceiveError = error{ HeadersReadFailed, InvalidHttpRequest, HttpConnectionClosing, Unauthorized, ClientExpectingContinue, BodyReadFailed, BodyTooLong, InvalidPublicKey, InteractionParseError } || std.mem.Allocator.Error;
    fn receive(self: *Connection, gpa: std.mem.Allocator, application_public_key: std.crypto.sign.Ed25519.PublicKey) ReceiveError!InteractionRequest {
        var arena_impl = try gpa.create(std.heap.ArenaAllocator);
        errdefer gpa.destroy(arena_impl);
        arena_impl.* = .init(gpa);
        errdefer arena_impl.deinit();
        const arena = arena_impl.allocator();

        const http_req = try arena.create(std.http.Server.Request);
        http_req.* = self.server.receiveHead() catch |err| switch (err) {
            error.ReadFailed => return error.HeadersReadFailed,
            error.HttpHeadersOversize, error.HttpHeadersInvalid, error.HttpRequestTruncated => return error.InvalidHttpRequest,
            error.HttpConnectionClosing => return error.HttpConnectionClosing,
        };

        var sig_buf: [64]u8 = undefined;
        const signature_headers = verify.SignatureHeaders.initFromHttpRequest(http_req, &sig_buf) catch {
            http_req.respond("", .{ .status = .unauthorized }) catch |respond_err| {
                logger.warn("IO error occurred while writing unauthorized response: {}", .{respond_err});
            };
            return error.Unauthorized;
        };

        if (http_req.head.expect) |_| {
            http_req.head.expect = null;
            http_req.respond("", .{ .status = .expectation_failed }) catch |err| {
                logger.warn("IO error occurred while writing error response: {}", .{err});
            };
            return error.ClientExpectingContinue;
        }

        var reader_buf: [1000]u8 = undefined;
        const body_reader = http_req.readerExpectNone(&reader_buf);

        const body = body_reader.allocRemaining(arena, .limited(1_000_000)) catch |err| {
            logger.err("error occurred while reading request body: {}", .{err});
            http_req.respond("", .{ .status = .internal_server_error }) catch |respond_err| {
                logger.warn("IO error occurred while writing internal_server_error response: {}", .{respond_err});
            };

            return switch (err) {
                error.OutOfMemory => error.OutOfMemory,
                error.StreamTooLong => error.BodyTooLong,
                error.ReadFailed => error.BodyReadFailed,
            };
        };

        verify.verify(signature_headers, body, application_public_key) catch |err| {
            switch (err) {
                error.InvalidPublicKey => {
                    logger.err("Application Public Key is invalid: {}", .{application_public_key});
                    http_req.respond("", .{ .status = .internal_server_error }) catch |respond_err| {
                        logger.warn("IO error occurred while writing error response: {}", .{respond_err});
                    };
                    return error.InvalidPublicKey;
                },
                error.SignatureVerificationError => {
                    http_req.respond("", .{ .status = .unauthorized }) catch |respond_err| {
                        logger.warn("IO error occurred while writing error response: {}", .{respond_err});
                    };
                    return error.Unauthorized;
                },
            }
        };

        return InteractionRequest.init(arena, body, http_req) catch |err| {
            logger.err("error while parsing interaction: {}", .{err});
            return error.InteractionParseError;
        };
    }
};

fn acceptLoop(self: *Server, io: std.Io) void {
    while (true) {
        const stream = self.net_server.accept(io) catch |err| switch (err) {
            error.ConnectionAborted,
            error.ProtocolFailure,
            => |e| {
                logger.warn("{}: continuing", .{e});
                continue;
            },
            error.SystemResources,
            error.NetworkDown,
            => |e| {
                logger.warn("{}: sleeping 10s", .{e});
                io.sleep(.fromSeconds(10), .awake) catch |ee| {
                    logger.warn("{} while sleeping; closing", .{ee});
                    return;
                };
                continue;
            },
            error.SocketNotListening,
            error.BlockedByFirewall,
            error.WouldBlock,
            error.ProcessFdQuotaExceeded,
            error.SystemFdQuotaExceeded,
            error.Canceled,
            error.Unexpected,
            => |e| {
                logger.err("{}: closing", .{e});
                return;
            },
        };
        // stream is closed in drainStream()

        self.group.concurrent(io, drainStream, .{ self, io, stream }) catch {
            std.log.err("unable to accept concurrency, request dropped", .{});
        };
    }
}

fn drainStream(self: *Server, io: std.Io, stream: std.Io.net.Stream) void {
    var conn: Connection = undefined;
    conn.init(io, stream);
    defer conn.close(io);

    while (true) {
        const req = conn.receive(self.gpa, self.application_public_key) catch |err| switch (err) {
            error.HttpConnectionClosing,
            => {
                return;
            },
            error.OutOfMemory,
            error.InvalidHttpRequest,
            error.Unauthorized,
            error.InteractionParseError,
            error.ClientExpectingContinue,
            error.BodyTooLong,
            => {
                logger.warn("error while receiving request: {}", .{err});
                continue;
            },
            error.InvalidPublicKey,
            => {
                std.debug.panic("invalid public key: {b64}", .{self.application_public_key.bytes});
            },
            error.HeadersReadFailed,
            error.BodyReadFailed,
            => {
                const inner_err = conn.reader.err orelse {
                    logger.warn("got {}, but conn.reader.err is not set", .{err});
                    return;
                };
                switch (inner_err) {
                    error.SystemResources,
                    error.NetworkDown,
                    error.AccessDenied,
                    error.Unexpected,
                    => {
                        logger.err("error receiving request: {} ({})", .{ err, inner_err });
                    },
                    error.ConnectionResetByPeer,
                    error.SocketUnconnected,
                    error.Canceled,
                    error.ConnectionTimedOut,
                    => {},
                }
                return;
            },
        };
        self.queue.putOne(io, req) catch return;
    }
}

const ReceiveInteractionError = std.Io.QueueClosedError || std.Io.Cancelable;

pub fn receiveInteraction(self: *Server, io: std.Io) ReceiveInteractionError!InteractionRequest {
    while (true) {
        var req = try self.queue.getOne(io);
        if (req.interaction.type == .ping) {
            defer req.deinit(self.gpa);
            req.respond(.initPong()) catch |err| {
                logger.warn("error responding to ping: {}", .{err});
            };
            continue;
        }

        return req;
    }
}
