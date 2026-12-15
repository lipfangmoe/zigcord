const std = @import("std");
const logger = @import("shared").logger;
const jconfig = @import("jconfig");
const model = @import("../model.zig");
const Snowflake = model.Snowflake;

const Message = @This();

id: Snowflake,
channel_id: Snowflake,
author: MessageAuthor,
content: []const u8,
timestamp: model.IsoTime,
edited_timestamp: ?model.IsoTime,
tts: bool,
mention_everyone: bool,
mentions: []const model.User,
mention_roles: []const model.Snowflake,
mention_channels: ?[]const ChannelMention = null,
attachments: []const Attachment,
embeds: []const Embed,
reactions: ?[]const Reaction = null,
nonce: ?Nonce = null,
pinned: bool,
webhook_id: ?Snowflake = null,
type: Type,
activity: ?Activity = null,
application: ?model.Application.Partial = null,
application_id: ?Snowflake = null,
flags: ?Flags = null,
message_reference: ?Reference = null,
message_snapshots: ?[]const Snapshot = null,
referenced_message: jconfig.Omittable(?*const Message) = .omit,
interaction_metadata: ?InteractionMetadata = null,
thread: ?model.Channel = null,
components: ?[]const model.components.TopLevelMessageComponent = null,
sticker_items: ?[]const model.Sticker.Item = null,
stickers: ?[]const model.Sticker = null,
position: ?i64 = null,
role_subscription_data: ?RoleSubscriptionData = null,
resolved: ?model.interaction.ResolvedData = null,
poll: ?model.Poll = null,
call: ?Call = null,

pub const jsonStringify = jconfig.stringifyWithOmit;

pub fn jsonParse(alloc: std.mem.Allocator, source: anytype, options: std.json.ParseOptions) !Message {
    return try jsonParseFromValue(
        alloc,
        try std.json.innerParse(std.json.Value, alloc, source, options),
        options,
    );
}

// custom parser is needed because parsing of `author` depends on the value of `webhook_id`
pub fn jsonParseFromValue(alloc: std.mem.Allocator, source: std.json.Value, options: std.json.ParseOptions) std.json.ParseFromValueError!Message {
    const object = switch (source) {
        .object => |obj| obj,
        else => return error.UnexpectedToken,
    };

    const author: MessageAuthor = blk: {
        if (object.get("webhook_id")) |_| {
            break :blk .{ .webhook = try std.json.innerParseFromValue(MessageAuthor.WebhookAuthor, alloc, object.get("author") orelse return error.MissingField, options) };
        } else {
            break :blk .{ .user = try std.json.innerParseFromValue(model.User, alloc, object.get("author") orelse return error.MissingField, options) };
        }
    };

    var message: Message = undefined;
    const message_typeinfo = @typeInfo(Message).@"struct";
    inline for (message_typeinfo.field_names, message_typeinfo.field_types, message_typeinfo.field_attrs) |field_name, FieldType, field_attrs| {
        if (comptime std.mem.eql(u8, field_name, "author")) {
            @field(message, "author") = author;
        } else {
            if (object.get(field_name)) |field_value| {
                @field(message, field_name) = std.json.innerParseFromValue(FieldType, alloc, field_value, options) catch |err| {
                    logger.err("json parsing error while parsing Message field \"{s}\": {}", .{ field_name, err });
                    return err;
                };
            } else {
                const default_opt: ?*const FieldType = @ptrCast(@alignCast(field_attrs.default_value_ptr));
                if (default_opt) |default| {
                    @field(message, field_name) = default.*;
                } else {
                    logger.err("Missing field: {s}", .{field_name});
                    return error.MissingField;
                }
            }
        }
    }
    return message;
}

pub const Partial = struct {
    id: ?Snowflake = null,
    channel_id: ?Snowflake = null,
    author: ?MessageAuthor = null,
    content: ?[]const u8 = null,
    timestamp: ?model.IsoTime = null,
    edited_timestamp: jconfig.Omittable(?model.IsoTime) = .omit,
    tts: ?bool = null,
    mention_everyone: ?bool = null,
    mentions: ?[]const model.User = null,
    mention_roles: ?[]const model.Snowflake = null,
    mention_channels: ?[]const ChannelMention = null,
    attachments: ?[]const Attachment = null,
    embeds: ?[]const Embed = null,
    reactions: ?[]const Reaction = null,
    nonce: ?Nonce = null,
    pinned: ?bool = null,
    webhook_id: ?Snowflake = null,
    type: ?Type = null,
    activity: ?Activity = null,
    application: ?model.Application.Partial = null,
    application_id: ?Snowflake = null,
    flags: ?Flags = null,
    message_reference: ?Reference = null,
    message_snapshots: ?[]const Snapshot = null,
    referenced_message: jconfig.Omittable(?*const Message) = .omit,
    interaction_metadata: ?InteractionMetadata = null,
    thread: ?model.Channel = null,
    components: ?[]const model.components.TopLevelMessageComponent = null,
    sticker_items: ?[]const model.Sticker.Item = null,
    stickers: ?[]const model.Sticker = null,
    position: ?i64 = null,
    role_subscription_data: ?RoleSubscriptionData = null,
    resolved: ?model.interaction.ResolvedData = null,
    poll: ?model.Poll = null,
    call: ?Call = null,
    shared_client_theme: ?SharedClientTheme = null,
    actor: ?model.User = null,

    pub const jsonStringify = jconfig.stringifyWithOmit;

    pub fn jsonParse(alloc: std.mem.Allocator, source: anytype, options: std.json.ParseOptions) !Message.Partial {
        return try Message.Partial.jsonParseFromValue(
            alloc,
            try std.json.innerParse(std.json.Value, alloc, source, options),
            options,
        );
    }

    // custom parser is needed because parsing of `author` depends on the value of `webhook_id`
    pub fn jsonParseFromValue(alloc: std.mem.Allocator, source: std.json.Value, options: std.json.ParseOptions) std.json.ParseFromValueError!Message.Partial {
        const object = switch (source) {
            .object => |obj| obj,
            else => return error.UnexpectedToken,
        };

        var message: Message.Partial = .{};
        if (object.get("author")) |author| {
            if (object.get("webhook_id")) |_| {
                message.author = .{ .webhook = try std.json.innerParseFromValue(MessageAuthor.WebhookAuthor, alloc, author, options) };
            } else {
                message.author = .{ .user = try std.json.innerParseFromValue(model.User, alloc, author, options) };
            }
        }
        const message_typeinfo = @typeInfo(Message.Partial).@"struct";

        var obj_iter = object.iterator();
        while (obj_iter.next()) |entry| {
            if (std.mem.eql(u8, entry.key_ptr.*, "author")) {
                continue;
            }
        }

        inline for (message_typeinfo.field_names, message_typeinfo.field_types) |field_name, FieldType| {
            if (comptime std.mem.eql(u8, field_name, "author")) {
                continue;
            }

            if (object.get(field_name)) |field_value| {
                @field(message, field_name) = std.json.innerParseFromValue(FieldType, alloc, field_value, options) catch |err| {
                    logger.err("json parsing error while parsing Message field \"{s}\": {}", .{ field_name, err });
                    return err;
                };
            }
        }
        return message;
    }
};

pub const Snapshot = struct {
    message: *Message.Partial,
};

pub const MessageAuthor = union(enum) {
    user: model.User,
    webhook: WebhookAuthor,

    pub const WebhookAuthor = struct {
        id: Snowflake,
        username: []const u8,
        avatar: ?[]const u8,
    };

    const Mixin = jconfig.InlineUnionMixin(@This());
    pub const jsonStringify = Mixin.jsonStringify;
    pub const jsonParse = Mixin.jsonParse;
    pub const jsonParseFromValue = Mixin.jsonParseFromValue;
};

pub const Attachment = struct {
    id: Snowflake,
    filename: []const u8,
    description: ?[]const u8 = null,
    content_type: ?[]const u8 = null,
    size: u64,
    url: []const u8,
    proxy_url: []const u8,
    height: jconfig.Omittable(?i64) = .omit,
    width: jconfig.Omittable(?i64) = .omit,
    ephemeral: ?bool = null,
    duration_secs: ?f64 = null,
    waveform: ?[]const u8 = null,
    flags: ?AttachmentFlags = null,

    pub const jsonStringify = jconfig.stringifyWithOmit;
};

pub const AttachmentFlags = packed struct(u64) {
    is_clip: bool = false,
    is_thumbnail: bool = false,
    is_remix: bool = false,
    is_spoiler: bool = false,
    contains_explicit_content: bool = false,
    is_animated: bool = false,
    contains_gore_content: bool = false,
    contains_self_harm_content: bool = false,
    _padding: u56 = 0,

    const Mixin = model.PackedFlagsMixin(@This());
    pub const format = Mixin.format;
    pub const formatNumber = Mixin.formatNumber;
    pub const jsonStringify = Mixin.jsonStringify;
    pub const jsonParse = Mixin.jsonParse;
    pub const jsonParseFromValue = Mixin.jsonParseFromValue;
};

pub const ChannelMention = struct {
    id: Snowflake,
    guild_id: Snowflake,
    type: model.Channel.Type,
    name: []const u8,
};

pub const Embed = struct {
    title: ?[]const u8 = null,
    type: ?EmbedType = null,
    description: ?[]const u8 = null,
    url: ?[]const u8 = null,
    timestamp: ?model.IsoTime = null,
    color: ?i64 = null,
    footer: ?Footer = null,
    image: ?Image = null,
    thumbnail: ?Image = null,
    video: ?Video = null,
    audio: ?Audio = null,
    provider: ?Provider = null,
    author: ?Author = null,
    fields: ?[]const Field = null,
    components: ?[]const model.components.TopLevelMessageComponent = null,
    flags: ?EmbedFlags = null,

    pub const jsonStringify = jconfig.stringifyWithOmit;

    pub const EmbedType = enum {
        rich,
        image,
        video,
        audio,
        gifv,
        article,
        link,
        poll_result,
        components,

        // enums are encoded as string by default, no need for custom jsonStringify
    };

    pub const Footer = struct {
        text: []const u8,
        icon_url: ?[]const u8 = null,
        proxy_icon_url: ?[]const u8 = null,

        pub const jsonStringify = jconfig.stringifyWithOmit;
    };

    pub const Video = struct {
        url: ?[]const u8 = null,
        proxy_url: ?[]const u8 = null,
        height: ?i64 = null,
        width: ?i64 = null,
        content_type: ?[]const u8 = null,
        placeholder: ?[]const u8 = null,
        placeholder_version: ?i63 = null,
        description: ?[]const u8 = null,
        flags: ?MediaFlags = null,

        pub const jsonStringify = jconfig.stringifyWithOmit;
    };

    pub const Image = struct {
        url: ?[]const u8 = null,
        proxy_url: ?[]const u8 = null,
        height: ?i64 = null,
        width: ?i64 = null,
        content_type: ?[]const u8 = null,
        placeholder: ?[]const u8 = null,
        placeholder_version: ?i63 = null,
        description: ?[]const u8 = null,
        flags: ?MediaFlags = null,

        pub const jsonStringify = jconfig.stringifyWithOmit;
    };

    pub const MediaFlags = packed struct(u64) {
        _unused: u4 = 0,
        is_animated: bool = false,
        _unused2: u59 = 0,

        const Mixin = model.PackedFlagsMixin(@This());
        pub const format = Mixin.format;
        pub const formatNumber = Mixin.formatNumber;
        pub const jsonParse = Mixin.jsonParse;
        pub const jsonParseFromValue = Mixin.jsonParseFromValue;
        pub const jsonStringify = Mixin.jsonStringify;
    };

    pub const Audio = struct {
        url: ?[]const u8 = null,
        proxy_url: ?[]const u8 = null,
        content_type: ?[]const u8 = null,
        description: ?[]const u8 = null,

        pub const jsonStringify = jconfig.stringifyWithOmit;
    };

    pub const Provider = struct {
        name: ?[]const u8 = null,
        url: ?[]const u8 = null,

        pub const jsonStringify = jconfig.stringifyWithOmit;
    };

    pub const Author = struct {
        name: []const u8,
        url: ?[]const u8 = null,
        icon_url: ?[]const u8 = null,
        proxy_icon_url: ?[]const u8 = null,

        pub const jsonStringify = jconfig.stringifyWithOmit;
    };

    pub const Field = struct {
        name: []const u8,
        value: []const u8,
        @"inline": ?bool = null,

        pub const jsonStringify = jconfig.stringifyWithOmit;
    };

    pub const EmbedFlags = packed struct(u64) {
        _unused: u4 = 0,
        contains_explicit_content: bool = false,
        is_content_inventory_entry: bool = false,
        contains_gore_content: bool = false,
        contains_self_harm_content: bool = false,
        _padding: u56 = 0,

        const Mixin = model.PackedFlagsMixin(@This());
        pub const format = Mixin.format;
        pub const formatNumber = Mixin.formatNumber;
        pub const jsonStringify = Mixin.jsonStringify;
        pub const jsonParse = Mixin.jsonParse;
        pub const jsonParseFromValue = Mixin.jsonParseFromValue;
    };
};

pub const Reaction = struct {
    count: i64,
    count_details: CountDetails,
    me: bool,
    me_burst: bool,
    emoji: model.Emoji.Partial,
    burst_colors: []const i64,

    pub const CountDetails = struct {
        burst: i64,
        normal: i64,
    };

    pub const Type = enum(u1) {
        normal,
        burst,
    };
};

pub const Nonce = union(enum) {
    int: i64,
    str: []const u8,

    pub const jsonStringify = jconfig.stringifyUnionInline;

    pub fn jsonParse(allocator: std.mem.Allocator, source: anytype, _: std.json.ParseOptions) !Nonce {
        const token = try source.nextAlloc(allocator, .alloc_if_needed);
        switch (token) {
            .number, .allocated_number => |number_str| {
                const number = try std.fmt.parseInt(i64, number_str, 10);
                return .{ .int = number };
            },
            .string, .allocated_string => |string| {
                return .{ .str = string };
            },
            else => return error.UnexpectedToken,
        }
    }

    pub fn jsonParseFromValue(_: std.mem.Allocator, source: std.json.Value, _: std.json.ParseOptions) !Nonce {
        return switch (source) {
            .integer => |int| .{ .int = int },
            .string, .number_string => |str| .{ .str = str },
            else => error.UnexpectedToken,
        };
    }
};

pub const Type = enum(u8) {
    default = 0,
    recipient_add = 1,
    recipient_remove = 2,
    call = 3,
    channel_name_change = 4,
    channel_icon_change = 5,
    channel_pinned_message = 6,
    user_join = 7,
    guild_boost = 8,
    guild_boost_tier_1 = 9,
    guild_boost_tier_2 = 10,
    guild_boost_tier_3 = 11,
    channel_follow_add = 12,
    guild_discovery_disqualified = 14,
    guild_discovery_requalified = 15,
    guild_discovery_grace_period_initial_warning = 16,
    guild_discovery_grace_period_final_warning = 17,
    thread_created = 18,
    reply = 19,
    chat_input_command = 20,
    thread_starter_message = 21,
    guild_invite_reminder = 22,
    context_menu_command = 23,
    auto_moderation_action = 24,
    role_subscription_purchase = 25,
    interaction_premium_upsell = 26,
    stage_start = 27,
    stage_end = 28,
    stage_speaker = 29,
    stage_topic = 31,
    guild_application_premium_subscription = 32,
    guild_incident_alert_mode_enabled = 36,
    guild_incident_alert_mode_disabled = 37,
    guild_incident_report_raid = 38,
    guild_incident_report_false_alarm = 39,
    purchase_notification = 44,
    _,

    pub const jsonStringify = jconfig.stringifyEnumAsInt;
};

pub const Activity = struct {
    type: ActivityType,
    party_id: ?[]const u8 = null,

    pub const ActivityType = enum(u8) {
        join = 1,
        spectate = 2,
        listen = 3,
        join_request = 5,
        stream_request = 6,

        pub const jsonStringify = jconfig.stringifyEnumAsInt;
    };
};

pub const Reference = struct {
    type: ?Reference.Type = null,
    message_id: ?Snowflake = null,
    channel_id: ?Snowflake = null,
    guild_id: ?Snowflake = null,
    fail_if_not_exists: ?bool = null,

    pub const jsonStringify = jconfig.stringifyWithOmit;

    pub const Type = enum(u2) {
        default = 0,
        forward = 1,

        pub const jsonStringify = jconfig.stringifyEnumAsInt;
    };
};

pub const Flags = packed struct(u64) {
    crossposted: bool = false, // 1 << 0
    is_crosspost: bool = false, // 1 << 1
    suppress_embeds: bool = false, // 1 << 2
    source_message_deleted: bool = false, // 1 << 3
    urgent: bool = false, // 1 << 4
    has_thread: bool = false, // 1 << 5
    ephemeral: bool = false, // 1 << 6
    loading: bool = false, // 1 << 7
    failed_to_mention_some_roles_in_thread: bool = false, // 1 << 8
    _unknown: u3 = 0,
    suppress_notifications: bool = false, // 1 << 12
    is_voice_message: bool = false, // 1 << 13
    has_snapshot: bool = false, // 1 << 14
    is_components_v2: bool = false, // 1 << 15
    _unknown2: u48 = 0,

    const Mixin = model.PackedFlagsMixin(@This());
    pub const format = Mixin.format;
    pub const formatNumber = Mixin.formatNumber;
    pub const jsonStringify = Mixin.jsonStringify;
    pub const jsonParse = Mixin.jsonParse;
    pub const jsonParseFromValue = Mixin.jsonParseFromValue;

    test "sanity" {
        try std.testing.expectEqual(Flags{ .is_components_v2 = true }, @as(Flags, @bitCast(@as(u64, 1 << 15))));
    }
};

pub const InteractionMetadata = struct {
    id: Snowflake,
    type: model.interaction.InteractionType,
    authorizing_integration_owners: std.json.ArrayHashMap(model.Snowflake),
    original_response_message_id: ?Snowflake = null,
    interacted_message_id: ?Snowflake = null,
    triggering_interaction_metadata: jconfig.Omittable(?*const InteractionMetadata) = .omit,

    pub const jsonStringify = jconfig.stringifyWithOmit;
};

pub const RoleSubscriptionData = struct {
    role_subscription_listing_id: Snowflake,
    tier_name: []const u8,
    total_months_subscribed: i64,
    is_renwal: bool,
};

pub const Call = struct {
    participants: []const Snowflake,
    ended_timestamp: jconfig.Omittable(?model.IsoTime) = .omit,

    pub const jsonStringify = jconfig.stringifyWithOmit;
};

pub const AllowedMentions = struct {
    parse: ?[]const AllowedMentionsType = null,
    roles: ?[]const Snowflake = null,
    users: ?[]const Snowflake = null,
    replied_user: ?bool = null,

    pub const jsonStringify = jconfig.stringifyWithOmit;

    pub const AllowedMentionsType = enum {
        roles,
        users,
        everyone,
    };
};

pub const SharedClientTheme = struct {
    colors: []const []const u8,
    gradient_angle: u10,
    base_mix: u7,
    base_theme: jconfig.Omittable(BaseTheme) = .omit,

    pub const jsonStringify = jconfig.stringifyWithOmit;
};

pub const BaseTheme = enum(u5) {
    unset,
    dark,
    light,
    darker,
    midnight,

    pub const jsonStringify = jconfig.stringifyEnumAsInt;
};

test "poll result" {
    const input =
        \\[{"type":"poll_result","id":"0","fields":[{"value":"redacted","name":"poll_question_text","inline":false},{"value":"redacted","name":"victor_answer_votes","inline":false},{"value":"redacted","name":"total_votes","inline":false},{"value":"redacted","name":"victor_answer_id","inline":false},{"value":"redacted","name":"victor_answer_text","inline":false}],"content_scan_version":0}]
    ;

    try jconfig.testing.expectParsedSuccessfully([]const Embed, std.testing.allocator, input, .{ .ignore_unknown_fields = true });
}

test "embeds" {
    const input = @embedFile("./test/message_embeds.test.json");

    try jconfig.testing.expectParsedSuccessfully([]const Embed, std.testing.allocator, input, .{ .ignore_unknown_fields = true });
}

test "embeds 2" {
    const input = @embedFile("./test/message_embeds2.test.json");

    try jconfig.testing.expectParsedSuccessfully([]const Embed, std.testing.allocator, input, .{ .ignore_unknown_fields = true });
}

test "snapshot" {
    const input = @embedFile("./test/message_snapshot.test.json");

    try jconfig.testing.expectParsedSuccessfully(Message, std.testing.allocator, input, .{ .ignore_unknown_fields = true });
}
