# dap

Declarative command-line parser for Zig (0.17.0).

![example help output](./resources/help-example-default.svg)
<details>
<summary>With localizations</summary>

![example help output in Russian](./resources/help-example-ru.svg)

![example help output in Simplified Chinese](./resources/help-example-zh.svg)

</details>

You declare the command line once, as a struct literal. `dap.generate` turns that declaration into a parser and a typed
`View` at compile time, so names, types, defaults and validation are checked by the compiler rather than at runtime.

<!-- BEGIN mktoc -->

- [dap](#dap)
- [Install](#install)
- [A flat CLI](#a-flat-cli)
- [A commanded CLI](#a-commanded-cli)
- [Internationalization](#internationalization)
- [Capabilities](#capabilities)
- [Building and testing](#building-and-testing)

<!-- END mktoc -->

## Install

Add this package as a dependency named `dap`, then import the module into the executable:

```zig
const dap = @import("dap");
```

The `build.zig` wiring, the generated namespace and its full contract are in
[AGENTS-SDK.md §1](./AGENTS-SDK.md#1-module-wiring) and [§2](./AGENTS-SDK.md#2-generated-namespace).

## A flat CLI

A download tool with a `-l/--login` option that falls back to `$USER`, a checked integer option, a repeatable
`-r/--retry` option, a required file argument, a greedy list of record ids, and the always-present `--help`:

```zig
const std = @import("std");
const dap = @import("dap");

const def = .{
    .login = dap.Flag([]const u8){
        .short = "l",
        .default = dap.Default(dap.String){ .env = "USER" },
        .validation = dap.Validate.stringNotEmpty,
        .help = "User login.",
    },
    .level = dap.Flag(u8){
        .short = "L",
        .default = dap.defaultValue(u8, 1),
        .validation = dap.Validate.intNotZero(u8),
        .help = "Verbosity level.",
    },
    .retry = dap.Flag([]u32){
        .short = "r",
        .default = dap.defaultValue([]u32, &.{}),
        .help = "Retry delay in seconds, one per occurrence.",
    },
    .path = dap.Argument([]const u8){
        .validation = dap.Validate.stringNotEmpty,
        .help = "Path of the file to download.",
    },
    .ids = dap.Argument([]u64){
        .help = "Record ids to fetch, at least one.",
    },
};

const CLI = dap.generate(
    dap.App{ .name = "api-downloader", .help = "Download a file from the API." },
    def,
);

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const argv = try init.minimal.args.toSlice(arena);

    var diag: dap.Diag = .{};
    defer diag.deinit(arena);

    // `argv[1..]` is pure payload: no binary name, no skipped token.
    const cli = try CLI.parse(arena, init, null, argv[1..], &diag);

    std.debug.print("{s} level={d} retries={d} {s} ids={d}\n", .{
        cli.login, cli.level, cli.retry.len, cli.path, cli.ids.len,
    });
}
```

```sh
$ api-downloader -l alice report.json 12 34
$ api-downloader -l alice -r 5 -r 10 report.json 12 34
$ api-downloader --help
```

`CLI.View` mirrors the declaration: `cli.login` is a `[]const u8`, `cli.level` a `u8`, `cli.retry` a `[]u32`,
`cli.path` a `[]const u8` and `cli.ids` a `[]u64`, each already decoded and validated. A bad value prints a diagnostic
plus the relevant help page to stderr and exits non-zero; `-h`/`--help` prints help and exits cleanly. A successful parse
returns a `View` you own, and an arena frees it in one go.

A value type may be wrapped in a mutable slice: `[]u64`, `[]bool`, `[]<Enumeration>` or a list of a custom type. A list
flag accumulates one element per occurrence (`-r 5 -r 10`), and a list argument is greedy and saturates its slot, so it
must be the last argument; `--` still feeds it, while `-1` stays a flag token, so negative values need `-- -1`.
`[]const u8` is the string value, so a repeatable string option is spelled `dap.StringList` (`[][]const u8`), the one
permitted level of slices; any other nesting is a compile error, so `[][]u64` and `[]const []const u8` are rejected.
A list with no default is required, `dap.Optional(dap.Flag([]u64))` keeps "absent" distinct from "empty", and
`dap.defaultValue([]u64, &.{})` spells "zero or more". Only a direct default is supported: an `.env` default on a list is
a compile error.

A boolean is accepted as `true`, `false`, `1`, `0`, `yes`, `no`, `on` or `off`, ASCII case-insensitive, wherever a bool
value is decoded: a bare `--switch`, `--switch=VALUE`, `-s=VALUE` and a positional bool token. A bool flag still never
consumes the following token, and an empty `--switch=` is invalid.

The bundled example app cannot show a variadic argument: its root level declares commands, and a declaration may not mix
commands with positional arguments.

Help texts read as sentences, so each `.help` literal ends with a period. Leave the existing punctuation alone when the
text already ends with `!`, `?`, `...`, a Unicode ellipsis (`…`), or a Unicode/full-width period (`。`, `．`).
Simplified Chinese should use `。` rather than an ASCII `.`.

## A commanded CLI

A workspace tool with global flags, two verbs, a nested command, and a hidden `completion` command that prints a shell
script generated from the same declaration:

```zig
const std = @import("std");
const dap = @import("dap");

const def = .{
    .verbose = dap.Flag(bool){ .short = "v", .help = "Print extra detail." },
    .build = dap.Command(.{ .help = "Compile the project." }, .{
        .jobs = dap.Flag(u8){ .short = "j", .default = dap.defaultValue(u8, 1), .help = "Parallel jobs." },
        .release = dap.Flag(bool){ .short = "r", .help = "Optimize for speed." },
    }),
    .serve = dap.Command(.{ .help = "Run the development server." }, .{
        .addr = dap.Flag([]const u8){ .help = "Listen address." },
        .watch = dap.Command(.{ .help = "Rebuild on change." }, .{}),
    }),
    .completion = dap.Command(.{ .help = "Print a completion script." }, .{
        .shell = dap.Argument(dap.Completion.ShellType){ .help = "Target shell." },
    }),
};

const CLI = dap.generate(
    dap.App{ .name = "workspace", .help = "Build and run the project." },
    def,
);

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const argv = try init.minimal.args.toSlice(arena);

    var diag: dap.Diag = .{};
    defer diag.deinit(arena);

    var cli = try CLI.parse(arena, init, null, argv[1..], &diag);
    defer CLI.deinit(&cli, arena);

    if (CLI.command(cli)) |cmd| switch (cmd) {
        .completion => |c| {
            try CLI.completion(arena, "workspace", switch (c.shell.view) {
                .bash => .bash,
                .zsh => .zsh,
                .fish => .fish,
            }, &CLI.default_locale).show(init.io);
            return;
        },
        .build => |b| std.debug.print("build jobs={d} release={}\n", .{ b.jobs, b.release }),
        .serve => |s| std.debug.print("serve {s}\n", .{s.addr}),
    } else {
        try CLI.usage(cli);
    }

    if (cli.verbose) std.debug.print("verbose on\n", .{});
}
```

```sh
$ workspace --verbose build --release --jobs 4
$ workspace serve --addr :8080 watch
$ workspace completion zsh
$ workspace serve --help
```

The `switch` tags are the declaration field names, not the wire names. Flags are addressable anywhere on the active
command chain: `workspace serve --verbose --addr :8080` assigns `--verbose` to the root `View`, so long and short names
must be unique along a chain and the compiler enforces it. Sibling commands and unrelated subtrees may each reuse a
spelling. Commands nest, and `CLI.command` accepts a `View` from any level, so dispatch can go as deep as the
declaration does.

Help follows the entered path: `workspace serve --help` describes `serve` with the root flags merged in, and a failure
deep in the tree renders that level's page. `CLI.usage(cli)` prints the same page, which is useful when no command was
given. Completion is generated from the declaration; `CLI.completion(allocator, app_name, shell, locale)` is lazy,
`app_name` is the name the script registers, not `App.name`, and `locale` selects the language of the static
descriptions (`i18n.locale(init.minimal.environ)` for the machine's locale, `&CLI.default_locale` for the declaration
default). The
route it serves for dynamic values runs at the very start of `CLI.parse`, so do file, socket or network work only after
parsing.

## Internationalization

Help and diagnostics can be rendered in a locale chosen at runtime from the environment. A declaration names a
translation with `.i18n` (field-name-shaped keys, unique across the whole tree); a
caller registers translations with `CLI.i18n()` and hands the builder to `parse`:

```zig
const def = .{
    .login = dap.Flag([]const u8){
        .short = "l",
        .i18n = "login_help",
        .help = "User login.",
    },
};

const CLI = dap.generate(
    dap.App{ .name = "api-downloader", .help = "Download a file.", .i18n = "app_help" },
    def,
);

// Every declared key must be supplied; `append` rejects a missing one at comptime.
const i18n = CLI.i18n()
    .append("ru", dap.I18n.ru.withUser(.{
        .app_help = "Скачать файл.",
        .login_help = "Логин пользователя.",
    }));

// In main:
var cli = try CLI.parse(arena, init, &i18n, argv[1..], &diag);
```

`parse` reads `LC_ALL`, `LC_MESSAGES` and `LANG` from `init.minimal.environ` in that order and matches the full tag
(`ru_RU`), then the language
(`ru`), then the declaration default for anything else. The selection is stored in the `View` and threaded through the
command handoff, so `-h`/`--help`, the failure page and `CLI.usage(view)` all render with it, while `CLI.helpText` keeps
the declaration default. The configured highlight is a recommendation: it is used only when the destination (stdout for
help and `usage`, stderr for the failure page) is a terminal that supports ANSI escape codes and `NO_COLOR` (read from
`init.minimal.environ`) is unset and non-empty; otherwise the page renders `.flat`. Passing `null` as the builder selects that same generated default, whose
text is the `.help` literals byte for byte. The prefilled templates are `dap.I18n.ru`, `zh`, `es`, `it`, `fr`, `de`,
`ko` and `ja`; `withUser` replaces the user map and seeds the `builtin_help` string. A key the selected locale lacks is
`error.UnknownTranslationKey`, never an English fallback. Shell completion is localized at generation time: the static
descriptions of keyed flags, commands, and enumeration values render in the locale handed to `CLI.completion`.

## Flag spellings and help width

`Flag(T)` has two knobs beyond `long`/`short`:

```zig
.count = dap.Flag(u8){
    .short = "C",
    .shortonly = true,          // reachable only as -C, never --count
    .value_placeholder = "N",   // renders -C=N instead of -C=COUNT
    .help = "Number of items.",
},
```

A `shortonly` flag requires a one-byte `short` from `[0-9A-Za-z]`, forbids an explicit `long`, and appears in help and
completion as `-C` only. A `value_placeholder` overrides the uppercased-name placeholder; a direct default still wins
in the flag section.

Boolean short flags combine POSIX-style, so `-rvf` is `-r -v -f`. A flag that takes a value never joins a combination
(`-vj` fails without consuming the next token), and a single flag keeps its own spelling (`-v=true`, `-C=3`).

The compact page targets `App.target_usage_width` (default 100, minimum 80) and narrows itself to the real terminal
width, never below 40 columns. Help text wraps inside a per-section column, a flag section falls back to a stacked
layout when the page is at most 60 columns wide or its flag column takes more than 38% of the page, and widths are
counted in terminal columns, so CJK text aligns. Flag rows
are ordered `--help` first, `--version` next, then by name.

## Capabilities

Everything below is specified in detail in [AGENTS-SDK.md](./AGENTS-SDK.md).

| Capability          | What you get                                                                                                             | Reference                                                  |
| ------------------- | ------------------------------------------------------------------------------------------------------------------------ | ---------------------------------------------------------- |
| Flags and arguments | `Flag(T)` and `Argument(T)`, verbatim wire names, short aliases, combined boolean shorts, `shortonly` flags, custom value placeholders | [§3.1–3.3](./AGENTS-SDK.md#31-names-and-requirements)      |
| Defaults            | environment fallback, direct defaults, `dap.defaultValue`; precedence `argv > env > direct > zero`                       | [§3.4](./AGENTS-SDK.md#34-defaultt-and-defaultvalue)       |
| Optional flags      | `?T` view fields so "absent" differs from zero; no defaults, no optional arguments                                       | [§3.5](./AGENTS-SDK.md#35-optional-flags)                  |
| Help grouping       | `Group` sections and headings, flat view fields                                                                          | [§3.6](./AGENTS-SDK.md#36-groupdef-name)                   |
| Alternatives        | `Alt` branches with typed nullable unions, `VariantNamed` tags, conflict detection                                       | [§3.7](./AGENTS-SDK.md#37-alt-and-variantnamed)            |
| Subcommands         | nested `Command`, synonyms, typed dispatch via `CLI.command`, global flag names, `--` terminator                         | [§3.8](./AGENTS-SDK.md#38-commandmeta-def-and-commandmeta) |
| Composition         | `Compose.shift` prefixing and short-name stripping, `Compose.concat` merging, compile-time clashes                       | [§3.9](./AGENTS-SDK.md#39-composition)                     |
| Value types         | builtin integers, floats and strings, mutable slices `[]T` of them, plus any custom type with `decode`/`encode`/`deinit` | [§4](./AGENTS-SDK.md#4-value-types)                        |
| Enumerations        | fixed wire-name sets via `Enumeration`, per-value help, completion candidates                                            | [§4.3](./AGENTS-SDK.md#43-enumerationt-and-enum)           |
| Validation          | `Validate.stringNotEmpty`, `Validate.intNotZero`, custom validators over wire, env and default values                    | [§11](./AGENTS-SDK.md#11-validation)                       |
| Diagnostics         | `Diag` messages, offending token and field, Levenshtein typo suggestions, failure exit behavior                          | [§7](./AGENTS-SDK.md#7-errors-and-diagnostics)             |
| Help rendering      | width-aware compact page, `HelpData` model, custom renderers, terminal-aware highlight and width, context-sensitive `usage` | [§8](./AGENTS-SDK.md#8-help)                             |
| Localization        | `.i18n` keys on the app, flags, arguments and commands, environment-selected locales, prefilled templates                | [§9](./AGENTS-SDK.md#9-internationalization)               |
| Shell completion    | bash/zsh/fish scripts, install targets, static candidates, argument values                                               | [§10](./AGENTS-SDK.md#10-completion)                       |
| Predictors          | native file fallback, `fs`, `disabled`, `launch`, `call`, `custom` callbacks through the hidden route                    | [§10.2](./AGENTS-SDK.md#102-predictors)                    |
| Ownership           | `CLI.deinit` releases strings, custom values, the active `Alt` branch and nested views                                   | [§12](./AGENTS-SDK.md#12-ownership)                        |
| Compile-time checks | declaration errors, duplicate names, global flag uniqueness, structural constraints                                      | [§13](./AGENTS-SDK.md#13-compile-time-constraints)         |

## Building and testing

```sh
zig build                  # compile the module and the example
zig build test             # unit tests for the core and composition
zig build completion-test  # opt-in: generated scripts in real shells
zig build run -- --help
```

`completion-test` is opt-in and never runs as part of `zig build test`; a missing shell is reported and skipped.
