//! Public entry point for the `dap` module. Re-exports the DSL surface from
//! the core implementation in `dap.zig`.

pub const App = @import("dap.zig").App;
pub const String = @import("dap.zig").String;
pub const StringList = @import("dap.zig").StringList;
pub const Kind = @import("dap.zig").Kind;
pub const Default = @import("dap.zig").Default;
pub const defaultValue = @import("dap.zig").defaultValue;
pub const Flag = @import("dap.zig").Flag;
pub const Optional = @import("dap.zig").Optional;
pub const Argument = @import("dap.zig").Argument;
pub const Group = @import("dap.zig").Group;
pub const Alt = @import("dap.zig").Alt;
pub const VariantNamed = @import("dap.zig").VariantNamed;
pub const Enum = @import("dap.zig").Enum;
pub const Enumeration = @import("dap.zig").Enumeration;
pub const CommandMeta = @import("dap.zig").CommandMeta;
pub const Command = @import("dap.zig").Command;
pub const Validate = @import("dap.zig").Validate;
pub const DecodeError = @import("dap.zig").DecodeError;
pub const ParseError = @import("dap.zig").ParseError;
pub const Diag = @import("dap.zig").Diag;
pub const Suggest = @import("dap.zig").Suggest;
pub const SuggestValid = @import("dap.zig").SuggestValid;
pub const HelpData = @import("dap.zig").HelpData;
pub const HelpError = @import("dap.zig").HelpError;
pub const HelpRendererStyle = @import("dap.zig").HelpRendererStyle;
pub const HelpRendererHighlight = @import("dap.zig").HelpRendererHighlight;
pub const HelpHighlight = @import("dap.zig").HelpHighlight;
pub const Completion = @import("dap.zig").Completion;
pub const generate = @import("dap.zig").generate;
pub const I18n = @import("i18n.zig").I18n;
pub const Compose = @import("compose.zig").Compose;
