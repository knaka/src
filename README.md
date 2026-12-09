# Sources

## Include Mise tasks.

The shell function tasks in [`.mise/`](./.mise/) are published on [Releases](https://github.com/knaka/src/releases) as standalone [mise](https://mise.jdx.dev/) file tasks, one zip per group. Each task embeds every script it sources, so it runs without this repository.

To use a group in another project, add its zip to `[task_config] includes` in the project's `mise.toml`:

```toml
[settings]
# Including tasks from a `zip::` source is experimental as of mise 2026.12.
experimental = true

[task_config]
includes = [
  "./.mise/tasks/",
  "zip::https://github.com/knaka/src/releases/download/v0.9.16/mise-tasks-docker-bash.zip",
  "zip::https://github.com/knaka/src/releases/download/v0.9.16/mise-tasks-session-sh.zip",
  ...
]
```

Pin each URL to a release tag. Then run the tasks as usual, e.g. `mise run docker:status`.

## Include mise configuration.

The configuration fragments in [`.mise/conf.d/`](./.mise/conf.d/), such as tool definitions, can be read into another project's `mise.toml` with a top-level `include`. Give each one as a `git::` URL, with the path in the repository after `//` and the tag as `ref`:

```toml
include = [
  "git::https://github.com/knaka/src.git//.mise/conf.d/msys2.toml?ref=v0.9.16",
  "git::https://github.com/knaka/src.git//.mise/conf.d/mdpp.toml?ref=v0.9.16",
]
```

Put `include` before any table such as `[settings]`, since a top-level key that follows a table header belongs to that table.

As of mise 2026.12.1, `[settings]` and `[deps.*]` tables are not taken from an included file. For a fragment that has them, such as [`js/.mise/conf.d/node.toml`](./js/.mise/conf.d/node.toml), merge its contents into the project's `mise.toml` by hand instead of including it.

## Bind shell function tasks of your own.

[`funcs:bind`](./.mise/tasks/funcs/bind.sh) turns the shell functions named `task_*` in a project's task files (`mise-tasks.sh`, `.mise/tasks-*.bash` and so on) into mise tasks: `task_docker__start` becomes `docker:start`, with the comment above the function as its description. It writes them as TOML tasks to `.mise/conf.d/`, one file per task file: `.mise/tasks-docker.bash` becomes `_bind-mise-tasks-docker-bash.toml`. Each run removes the binding files it wrote before and writes them from scratch. Given task files as arguments, it binds those instead of the ones at the conventional locations; with `--with-conventional`, it binds both.

`#MISE` lines between the comment and the function add settings to that task. A `#MISE_ALL` line adds its setting to every task defined below it in the same file, so a setting shared by a group of tasks is written once:

```bash
#MISE_ALL tools.chezmoi = "{{ vars.chezmoi_version | default(value='2.74.2') }}"

# Show managed overlaid files.
#MISE dir = "{{ cwd }}"
task_overlay__managed() {
  chezmoi managed
}
```

The exported file tasks in the zips carry these settings too.

`#MISE_ALL` and `#MISE` lines end up together in each task's TOML, so one setting must not be given by both. Write tables such as `env` and `tools` with dotted keys, `env.NAME = "value"`, rather than as inline tables, `env = { NAME = "value" }`: dotted keys add to the same table, so `#MISE_ALL env.A = …` and `#MISE env.B = …` give the task both variables, while an inline table cannot be added to. A setting that is not a table, such as `depends` or `dir`, cannot be merged, so use `#MISE_ALL` for it only if no task in the file sets it itself.

The script is self-contained, so another project can define the task from its URL in `mise.toml`. Its `#MISE` headers, such as the description, still apply:

```toml
[tasks."funcs:bind"]
file = "https://raw.githubusercontent.com/knaka/src/v0.9.16/.mise/tasks/funcs/bind.sh"
```

Then run `mise run funcs:bind` again whenever you add, remove or rename a task function. As with the zips, pin the URL to a tag.
