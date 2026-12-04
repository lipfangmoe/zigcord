//! Server which listens for Discord Interactions.
//! Only need to call `deinit()` if created via `init(...)`.
//! If you have an existing `std.net.Address`, it is okay to create this struct via struct initialization.

const std = @import("std");

const logger = @import("shared").logger;
const Server = @This();
const InteractionRequest = @import("./InteractionRequest.zig");
const verify = @import("./verify.zig");

application_public_key: std.crypto.sign.Ed25519.PublicKey,
net_server: std.Io.net.Server,
queue: *std.Io.Queue(InteractionRequest),

const application_public_key_bytes_len = std.crypto.sign.Ed25519.PublicKey.encoded_length;
const application_public_key_hex_len = application_public_key_bytes_len * 2; // requires 2 hex digits to represent 1 byte

pub fn init(io: std.Io, address: std.Io.net.IpAddress, application_public_key_hex: [application_public_key_hex_len]u8, queue: *std.Io.Queue(InteractionRequest)) !Server {
    const net_server = try address.listen(io, .{ .reuse_address = true });
    var application_public_key_bytes: [application_public_key_bytes_len]u8 = undefined;
    const slice = std.fmt.hexToBytes(&application_public_key_bytes, &application_public_key_hex) catch return error.InvalidApplicationKey;
    if (slice.len != application_public_key_bytes_len) {
        return error.InvalidApplicationKey;
    }

    return .{
        .net_server = net_server,
        .application_public_key = std.crypto.sign.Ed25519.PublicKey.fromBytes(application_public_key_bytes) catch return error.InvalidApplicationKey,
        .queue = queue,
    };
}

/// Only need to call `deinit()` if created via `init(...)`
pub fn deinit(self: *Server, io: std.Io) void {
    self.net_server.deinit(io);
}

pub const Connection = struct {
    stream: std.Io.net.Stream,
    reader_buf: [1000]u8,
    writer_buf: [1000]u8,
    reader: std.Io.net.Stream.Reader,
    writer: std.Io.net.Stream.Writer,
    server: std.http.Server,

    pub fn new(gpa: std.mem.Allocator, io: std.Io, stream: std.Io.net.Stream) !*Connection {
        const conn = try gpa.create(Connection);
        errdefer gpa.destroy(conn);

        conn.reader = .init(stream, io, &conn.reader_buf);
        conn.writer = .init(stream, io, &conn.writer_buf);
        conn.server = .init(&conn.reader.interface, &conn.writer.interface);

        return conn;
    }

    pub fn destroy(self: *Connection, gpa: std.mem.Allocator, io: std.Io) void {
        self.stream.close(io);
        gpa.destroy(self);
    }

    pub fn receiveLoop(self: *Connection, gpa: std.mem.Allocator) void {
        while (true) {
            var arena_ownership_changed = false;
            var arena_impl = try gpa.create(std.heap.ArenaAllocator);
            errdefer if (!arena_ownership_changed) gpa.destroy(arena_impl);
            arena_impl.* = .init(gpa);
            errdefer if (!arena_ownership_changed) arena_impl.deinit();
            const arena = arena_impl.allocator();

            const http_req = try arena.create(std.http.Server.Request);
            http_req.* = self.server.receiveHead() catch |err| {
                logger.warn("error occurred while receiving headers: {}", .{err});
                continue;
            };

            var sig_buf: [64]u8 = undefined;
            const signature_headers = verify.SignatureHeaders.initFromHttpRequest(http_req, &sig_buf) catch |err| {
                logger.warn("error occurred while looking for signature headers: {}", .{err});
                http_req.respond("", .{ .status = .unauthorized }) catch |respond_err| {
                    logger.warn("IO error occurred while writing error response: {}", .{respond_err});
                };
                continue;
            };

            var reader_buf: [1000]u8 = undefined;
            const body_reader = http_req.readerExpectContinue(&reader_buf) catch |err| {
                logger.err("http error occurred while writing a response to 100-continue: {}", .{err});
                http_req.respond("", .{ .status = .expectation_failed }) catch |respond_err| {
                    logger.warn("IO error occurred while writing error response: {}", .{respond_err});
                };
                return error.HttpError;
            };

            const body = body_reader.allocRemaining(arena, .limited(1_000_000)) catch |err| {
                logger.err("error occurred while reading request body: {}", .{err});
                http_req.respond("", .{ .status = .internal_server_error }) catch |respond_err| {
                    logger.warn("IO error occurred while writing error response: {}", .{respond_err});
                };
                return error.BodyReadError;
            };

            verify.verify(signature_headers, body, self.application_public_key) catch |err| {
                switch (err) {
                    error.InvalidPublicKey => {
                        logger.err("Application Public Key is invalid: {}", .{self.application_public_key});
                        http_req.respond("", .{ .status = .internal_server_error }) catch |respond_err| {
                            logger.warn("IO error occurred while writing error response: {}", .{respond_err});
                        };
                        return error.InvalidPublicKey;
                    },
                    error.SignatureVerificationError => {
                        logger.warn("Signature verification failed, responding with 401", .{});
                        http_req.respond("", .{ .status = .unauthorized }) catch |respond_err| {
                            logger.warn("IO error occurred while writing error response: {}", .{respond_err});
                        };
                        continue;
                    },
                }
            };

            var req = InteractionRequest.init(arena, body, http_req) catch |err| {
                logger.err("error while parsing interaction: {}", .{err});
                return error.InteractionParseError;
            };
            arena_ownership_changed = true;

            if (req.interaction.type == .ping) {
                defer req.deinit(gpa);

                try req.respond(.initPong());
                continue;
            }

            return req;
        }
    }
};

fn acceptLoop(self: *Server, gpa: std.mem.Allocator, io: std.Io) !void {
    while (true) {
        const stream = self.net_server.accept(io) catch |err| switch (err) {
            error.Canceled => return error.Canceled,
            else => {
                logger.warn("error occurred while accepting request: {}", .{err});
                continue;
            },
        };

        const conn: *Connection = try .new(gpa, io, stream);
    }
}

pub fn receiveInteraction(self: *Server, gpa: std.mem.Allocator, io: std.Io) !InteractionRequest {
    while (true) {}
}
