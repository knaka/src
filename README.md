# Sources

## Include Mise tasks.

The shell function tasks in [`.mise/`](./.mise/) are published on [Releases](https://github.com/knaka/src/releases) as standalone [mise](https://mise.jdx.dev/) file tasks, one zip per group. Each task embeds every script it sources, so it runs without this repository.

To use a group in another project, add its zip to `[task_config] includes` in the project's `mise.toml`:

```toml
[settings]
# Including tasks from a `zip::` source is experimental as of mise 2026.12.
experimental = true

[vars]
foo_version = "v0.9.0"

[task_config]
includes = [
  "./.mise/tasks/",
  "zip::https://github.com/knaka/src/releases/download/{{ vars.foo_version }}/mise-tasks-docker-bash.zip",
  "zip::https://github.com/knaka/src/releases/download/{{ vars.foo_version }}/mise-tasks-session-sh.zip",
  ...
]
```

Then run the tasks as usual, e.g. `mise run docker:status`.

## Bind shell function tasks of your own.

[`funcs:bind`](./.mise/tasks/funcs/bind.sh) turns the shell functions named `task_*` in a project's task files (`mise-tasks.sh`, `.mise/tasks-*.bash` and so on) into mise tasks: `task_docker__start` becomes `docker:start`, with the comment above the function as its description. It writes them as TOML tasks to `.mise/conf.d/_function-task-bindings.toml`.

The script is self-contained, so another project can define the task from its URL in `mise.toml`. Its `#MISE` headers, such as the description, still apply:

```toml
[tasks."funcs:bind"]
file = "https://raw.githubusercontent.com/knaka/src/v0.9.0/.mise/tasks/funcs/bind.sh"
```

Then run `mise run funcs:bind` again whenever you add, remove or rename a task function. As with the zips, pin the URL to a tag.
