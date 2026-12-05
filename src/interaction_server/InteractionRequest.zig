const std = @import("std");
const model = @import("model");
const rest = @import("rest");

arena: std.mem.Allocator,
interaction: model.interaction.Interaction,
http_request: *std.http.Server.Request,

const InteractionRequest = @This();

pub fn init(arena: std.mem.Allocator, body: []const u8, http_request: *std.http.Server.Request) !InteractionRequest {
    const interaction = try std.json.parseFromSliceLeaky(model.interaction.Interaction, arena, body, .{ .allocate = .alloc_always, .ignore_unknown_fields = true });

    return .{ .arena = arena, .interaction = interaction, .http_request = http_request };
}

pub fn deinit(self: InteractionRequest, gpa: std.mem.Allocator) void {
    const arena: *std.heap.ArenaAllocator = @ptrCast(@alignCast(self.arena.ptr));
    arena.deinit();
    gpa.destroy(arena);
}

/// should be called extremely quickly after receiving the request. if you
/// need more time to respond, respond quickly with a deferred InteractionResponse type,
/// then use one of the .followup* methods when you're ready to respond.
pub fn respond(self: *InteractionRequest, response_body: model.interaction.InteractionCallback) !void {
    const response_body_json = try std.json.Stringify.valueAlloc(self.arena, response_body, .{});
    try self.http_request.respond(
        response_body_json,
        .{ .extra_headers = &.{.{ .name = "content-type", .value = "application/json" }} },
    );
}

/// should be called extremely quickly after receiving the request. if you
/// need more time to respond, respond quickly with a deferred InteractionResponse type,
/// then use one of the .followup* methods when you're ready to respond.
pub fn respondMultipart(self: *InteractionRequest, response_body: rest.EndpointClient.CreateInteractionResponseFormBody) !void {
    const content_type = self.arena.print("multipart/form-data; boundary={s}", .{rest.multipart_boundary}) catch return std.mem.Allocator.Error.OutOfMemory;

    const transfer_encoding = try rest.multipart.getTransferEncoding(response_body, "files");
    const content_length = switch (transfer_encoding) {
        .content_length => |len| len,
        .chunked => null,
        .none => unreachable,
    };

    var buf: [1000]u8 = undefined;
    const body_writer = try self.http_request.respondStreaming(&buf, .{
        .content_length = content_length,
        .respond_options = .{ .extra_headers = &.{.{ .name = "content-type", .value = content_type }} },
    });

    try body_writer.writer.print("{f}", .{response_body.fmt("files")});
    try body_writer.flush();
    try body_writer.end();
}

/// send a followup request which edits the original message
pub fn followupEditOriginal(
    self: InteractionRequest,
    client: *rest.EndpointClient,
    body: rest.EndpointClient.EditWebhookMessageJsonBody,
) !rest.RestClient.Result(model.Message) {
    return try client.editOriginalInteractionResponse(self.interaction.application_id, self.interaction.token, body);
}

/// send a followup request which edits the original message, with a form body allowing for file uploads
pub fn followupEditOriginalMultipart(
    self: InteractionRequest,
    client: *rest.EndpointClient,
    body: rest.EndpointClient.EditWebhookMessageFormBody,
) !rest.RestClient.Result(model.Message) {
    return try client.editOriginalInteractionResponseMultipart(self.interaction.application_id, self.interaction.token, body);
}

/// send a followup request which deletes the original message
pub fn followupDeleteOriginal(
    self: InteractionRequest,
    client: *rest.EndpointClient,
) !rest.RestClient.Result(void) {
    return try client.deleteOriginalInteractionResponse(self.interaction.application_id, self.interaction.token);
}

/// send a followup request which sends a new message
pub fn followupNewMessage(
    self: InteractionRequest,
    client: *rest.EndpointClient,
    body: rest.EndpointClient.ExecuteWebhookJsonBody,
) !rest.RestClient.Result(model.Message) {
    return try client.createFollowupMessage(self.interaction.application_id, self.interaction.token, body);
}

/// send a followup request which sends a new message, with a form body allowing for file uploads
pub fn followupNewMessageMultipart(
    self: InteractionRequest,
    client: *rest.EndpointClient,
    body: rest.EndpointClient.ExecuteWebhookFormBody,
) !rest.RestClient.Result(model.Message) {
    return try client.createFollowupMessage(self.interaction.application_id, self.interaction.token, body);
}

/// send a followup request which edits a message that was previously sent with followupNewMessage()
pub fn followupEditNewMessage(
    self: InteractionRequest,
    client: *rest.EndpointClient,
    message_id: model.Snowflake,
    body: rest.EndpointClient.EditWebhookMessageJsonBody,
) !rest.RestClient.Result(model.Message) {
    return try client.editFollowupMessage(self.interaction.application_id, self.interaction.token, message_id, body);
}

/// send a followup request which edits a message that was previously sent with followupNewMessage(),
/// with a form body allowing for file uploads
pub fn followupEditNewMessageMultipart(
    self: InteractionRequest,
    client: *rest.EndpointClient,
    message_id: model.Snowflake,
    body: rest.EndpointClient.EditWebhookMessageFormBody,
) !rest.RestClient.Result(model.Message) {
    return try client.editFollowupMessageMultipart(self.interaction.application_id, self.interaction.token, message_id, body);
}
