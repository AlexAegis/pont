# [pont](./pont.sh)

[![Test](https://github.com/AlexAegis/pont/workflows/Test/badge.svg)](https://github.com/AlexAegis/pont/actions?query=workflow%3ATest) [![Lint](https://github.com/AlexAegis/pont/workflows/Lint/badge.svg)](https://github.com/AlexAegis/pont/actions?query=workflow%3ALint) [![Codacy Badge](https://api.codacy.com/project/badge/Grade/64033c40165747fa8abe7d5a6d706a65)](https://www.codacy.com/manual/AlexAegis/pont?utm_source=github.com&utm_medium=referral&utm_content=AlexAegis/pont&utm_campaign=Badge_Grade) [![codecov](https://codecov.io/gh/AlexAegis/pont/branch/master/graph/badge.svg)](https://codecov.io/gh/AlexAegis/pont)

> Check my [dotfiles](https://github.com/alexaegis/dotfiles) as a live example

![logo](./docs/images/logo.svg)

## What is `pont`

It's a single shell script designed to install programs and personal configs
in bulk with minimal config. Depending on your setup, it's capable of
installing every program you use with their configurations from a fresh
install.

The programs and configurations are stored in `dotmodules` which is just a
directory with scripts and folders named in a conventional manner. The names
of these files are the configuration itself. If I'd use a configuration file
it would require mentioning the directories you want to interact with. I've
cut out the config and store every metadata in filenames. More on this in the
[dotmodules](#dotmodules) section.

For example, using this script and an extensive set of dotmodules, on a fresh
arch install after downloading my dotfiles repository I can just issue this
command:

```sh
pont +arch
```

And then it will install every single thing I specified there without
assistance. In order.

_But that could be done by having a single set of applications in an install
script, and all my config in a repository, right?_

Yes, but what if you use multiple setups at once? Or you'd like to configure
just only a few things on a remote server? Why would you add your X config to
WSL? What if you distro hop a lot because you're experimenting?

But even if you use it for a single system it does have it's advantages.
Separating everything into it's little bundles helps keeping track of things.
If you wan't to tweak some configurations you only have to go to one place, and
**you get to see all related files in one module**. You can see what other
modules you made this one depend on.

Configuration is just one part. But oftentime things require a little setup.
Downloading a repository, compilation, installation. Installing and enabling
services. These things can also be in an install script. You don't have to
remember things. With these scripts you can always replay the setup you did.

A modular design allows you to focus on one thing at once, and organize your
configuration.

> It's my first shell script project so please leave issues, if you have any

![xkcd - Automation](https://imgs.xkcd.com/comics/automation.png)

## Why the name

This project was originally named `dot` but there is a `graphviz` utility
by that name already. Another candidate was
`dotman` but there are dozens of `dotman` repositories already.

But `pont` was free and it means `dot` in hungarian, and bridge in french.
Which I guess makes sense given the heavy use of symlinks.

## Prerequisites

A mostly [POSIX](https://en.wikipedia.org/wiki/POSIX) compatible shell on
`/bin/sh` to run `pont` itself. `bash` and `zsh` will work fine. It was
developed on `dash` and it does not utilize local variables.

A key component of `pont` is `stow` which handles the symlinks between the
modules and the target, but it's not needed to run `pont` itself and execute
modules that do not require linking. Meaning on a fresh install `pont` can set
this dependency up for you if you have a module that deals with this and do
not utilize linking.

### On Windows

`pont` works but has somewhat limited capabilities when running on a Windows
POSIX compatibility layer such as `MINGW`. But is usable as a conditional,
dependency tree resolving script runner.

> Windows Support is limited as I only use basic functinalities and is not
> tested beyond that.

Caveats on Windows:

- Stow is not available (It would be disabled even if it were as it would
  just cause problems)
- Limited to running PowerShell scripts with `*.ps1` file extension.
- Since the PowerShell scripts are not running directly from PowerShell
  a shebang is needed in every script: `#!/usr/bin/env powershell`
- Has to be invoked from an elevated environment (For example `Git Bash` when
  running with `Run As Administrator`) manually if the scrips you try to run
  require this.
- Scripts must not have `.root.` in it's
  [second segment](#Second-segment,-privileges) because `sudo` is not
  available in these environments and `pont` would try to invoke it when a
  scripts demands privilege elevation.

> This enables modules to be installed on both kind of systems without
> conflict or excessive configuration. Most of the time they would be mutually
> exclusive so you would either need a lot of
> [`conditionfiles`](#Conditional-modules) (To limit modules into certain OS')
> or condition everything in it to windows or not windows. Disabling automatic
> symlinking on Windows altogether is the easier choice. If needed you can
> always write the PowerShell script to do the symlinking. To run a PowerShell
> install script on linux, give it the `sh` extension and keep the shebang.

## Installation

This repository can be used to download and install `pont`. It can also act
as a dotmodule itself. You can inclide this repository as a submodule to your
dotfiles repo.

TODO: Make online installation script, let it download itself.

### Using `pont` itself

If you have this repository as a submodule among your modules, you can install
it with itself. It's linking it to `~/.local/bin/pont` and if it has `root`
privileges then `/usr/local/bin/pont` too, with the manpage.

```sh
~/.dotfiles/modules/pont/pont.sh pont
```

### As a zsh plugin

This repository also contains `zsh` autocompletions

If you're using [Antidote](https://getantidote.github.io/) then add
this entry to your plugin file to get `pont` autocompletions:

```sh
alexaegis/pont
```

> The zsh plugin does not put `pont` to the path as using both solution would
> cause confusion

Autocompletions will list all presets, tags and modules when triggered. When
typing a `-`, triggering the autocompletion will list all flags. The lists come
from `pont -A`, `pont -P` and `pont -T`, so the shell has to find `pont`, as a
command on the path or as a function. Like every run of pont, these source your
user pontrc files.

## Usage

Whether you chose to put it on your path or not, using it is the same.

If you decide to use `pont` in to manage your dotfiles, please add `pont` as
a tag!

### Configuration

It does not require any configuration, but most things can be configured
through a `pontrc` file which is read from every common user configuration
directory in this order:

```sh
${XDG_CONFIG_HOME:-"$HOME/.config"}/pont/pontrc
${XDG_CONFIG_HOME:-"$HOME/.config"}/pontrc
$HOME/.pontrc
```

Pass `--config-file <FILE>` to source another `pontrc` file after those user
files. `--help` and `--version` exit before sourcing any `pontrc` file.

The configuration file is a standard shell script and will be simply sourced
in `pont` after the defaults have been set but before the flags have been set
from the command line. Meaning you can override the defaults.
To see what you can set, check the script, search for the sourcing of the
config file. Everything above that is overridable.

#### Examples

These ones can be only configured through the files, or by hand, when
executing `pont` like `PONT_TARGET="./target" pont <module1> <module2>...`

A `${VAR:-default}` line has no effect on a variable that already has a
nonempty default, such as `PONT_MODULES_HOME`, so assign the value directly. A
value from a config file replaces the value from the environment, so copy only
the lines that you change.

```sh
# The target of module packages. Default: the home folder of SUDO_USER under
# sudo, else of USER. It can differ from $HOME under sudo.
PONT_TARGET="$HOME/target"
# Your dotfiles location. Default: two levels above the folder of pont.sh,
# such as ~/.dotfiles for ~/.dotfiles/modules/pont/pont.sh
DOTFILES_HOME="$HOME/.dotfiles"
# pont derives the module, preset and template folders from DOTFILES_HOME
# before it reads this file, so set them again when you change it here.
# Dotmodules will be searched here. Only direct descendant folders.
PONT_MODULES_HOME="$DOTFILES_HOME/modules"
# Presets will be searched from here, recursively
PONT_PRESETS_HOME="$DOTFILES_HOME/presets"
# The template that new modules are scaffolded from
PONT_TEMPLATE_HOME="$DOTFILES_HOME/template"
# Modules to always include regardless of selection
PONT_BASE_MODULES="base sys"
# The extension of preset files
PONT_PRESET_EXTENSION=".preset"
```

```sh
# Will always remove broken symlinks after execution in PONT_TARGET
PONT_CLEAN_SYMLINKS=1
# Makes it execute `chmod u+x` before non-pull actions on executed module
# scripts and '.*.(sh|zsh|bash|fish|dash)' files starting with `#!` that lack
# owner execute permission, except in subfolders with their own .git, such as
# submodules and nested clones. Sourced shell files without `#!` stay untouched.
PONT_FIX_PERMISSIONS=1
```

For a user who does not install packages, such as a separate user that runs
coding agents:

```sh
# Also skips the scripts that require a package manager
PONT_ROOT_FLAG=0
# Absolute path for the install hashes, outside the module folders
PONT_HASH_HOME="$XDG_STATE_HOME/pont/hashes"
# Its chmod changes files in the dotfiles
PONT_FIX_PERMISSIONS=0
```

- `PONT_PACKAGE_MANAGERS` lists the package managers, separated by spaces (see
  its value with `pont -E`).
- A skipped script that requires a package manager counts as done, even when
  that package manager is not installed. The fallbacks of its install group
  do not run.
- Update and remove scripts have no install groups, so their fallbacks still
  run.
- If you set `PONT_HASH_HOME` after modules are already installed, pont does
  not find their old hashes there (those are in the module folders). It treats
  the modules as not installed until each one is installed again.

### Installing dotmodules

You can optionally set flags, then as much modules/presets/tags as you want.

```sh
pont [-flags] modules...
```

## Dotmodules

> For reference you can also check the [template](./template) directory,
> which containes examples and short description on every available file
> or some of my modules.

When installing a dotmodule successfully, a `.tarhash` file will be created
in the modules directory, or in `PONT_HASH_HOME` when it is set. (Should be
.gitignored). This containes a hash
calculated from the content of the module at the time of install. This enables
`pont` to skip any module that is **already installed** and
**has not changed since**. This is especially important when installing
modules with large dependency trees.

A module whose stow fails, for example because a real file is in the way of a
link, fails like a module whose install script fails. Before pont stows a
package, it simulates the restow with `stow -n -R`. If the simulation fails, for
example on a conflict, the package keeps its links. pont deletes the `.tarhash`
of the module, so `-I` and `-O` no longer list it. `-i` and `-o` select it only
as a dependency of a module that they select. A later run that selects the
module tries it again. A deprecated module is tried again only with `-f`. pont
runs the other modules, then exits with 1 when a module failed, such as on a
failed stow or script, or a syntax error in its `.condition`.

pont also exits with 1 after one of these errors:

- a name to install, update or remove that matches no module, such as a
  selected name or a dependency
- a syntax error in the condition of a dependency, preset or tag entry

> The `.tarhash` file marks a module installed.

Modules that are already installed can be forced to be reinstalled using the
`-f` or `--force` flags. It just makes it ignore the hashfile.

### Listing installed modules

Installed modules can be listed and `sort`ed using the `-I` or
`--list-installed` flags. These flags make `pont` exit immediately.

```sh
pont -I
```

Tip: use `wc -l` to count the result of these queries

```sh
pont -I | wc -l
```

### Listing module sources

`pont --list-sources` prints a tab-separated table and exits before running
queued actions. It reads local Git data after loading the usual configuration
files. It does not fetch or initialize submodules.

Each row describes one submodule in the dotfiles index, including inactive
submodules. The table excludes submodules tracked inside another repository.

- `path`: checkout path relative to `DOTFILES_HOME`.
- `repository`: URL from `.gitmodules` without URL user information, query
  or fragment. SSH paths such as `git@example.org:org/repo` keep the username.
- `tracked_branch`: branch used by `pont -p`. Git configuration overrides
  `.gitmodules`. A `.` selects the current dotfiles branch. `(default)` means
  the remote chooses the branch.
- `revision`: full commit ID of the checkout's `HEAD` or `uninitialized`.
- `module`: first directory under `PONT_MODULES_HOME` on the checkout path.
  A submodule inside a module belongs to that module.
- `installed`: `yes` if `pont -I` lists the module, `no` otherwise.
  Both `module` and `installed` show `n/a` outside the modules directory.

The command fails without printing the table if it cannot read a checkout,
resolve a `.` branch or match a submodule to its declaration. Both the listing
and `pont -p` reject conflicted submodule entries, ambiguous paths and control
characters in paths or branch names.

### Listing available modules

Available modules can be listed and `sort`ed using the `-A` or
`--list-modules` flags. These flags make `pont` exit immediately.

```sh
pont -A
```

### Listing deprecated modules

Deprecated modules (Explicitly marked as deprecated) can be listed and
`sort`ed using the `-D` or `--list-deprecated` flags.
These flags make `pont` exit immediately.

```sh
pont -D
```

### Listing outdated modules

Outdated modules (Modules with changed hash since their last installation)
can be listed and `sort`ed using the `-O` or `--list-outdated` flags.
These flags make `pont` exit immediately.

> Since this command re-hashes all install modules it can take a while

```sh
pont -O
```

## Content of a module

Every module can have 3 kinds of files inside, each of them being optional.
An empty module is a valid module too.

## Installation scripts

> Using [script selection flags](#Flagged-scripts), install scripts are
> getting automatically excluded from execution but re-adding the `-x` flag
> after these, these scripts can be re-enabled.

These scripts are what supposed to install packages for your module to work.
And they will run by default when installing a module.

> They are not the only way to describe the installation process of a module.
> A module without installation scripts can use a `Makefile` instead. See the
> [Makefiles](#Makefiles) section for more.

Since package management is unique to each system, and not just by having
different commands to install a package. Often their name is different. Or
on a particular distribution you need to install more, or different packages,
or having to add `PPA`s on debian systems etc etc.

So instead of making an overcomplicated solution I let the modules decide
how to install something. This gives great control since you're the one making
the script, `pont` just executes them.

> I may make an easy install for simple cases but this solution will stay
> as it can be used for anything, not just installation

These scripts can also be used to do some other things, like copying a
configuration file into `/etc`

### The scripts names decide how and when they will run

A script name has the form `<kind>.<privilege>[.<condition>].<extension>`.
`pont` runs a file of the module folder only when its name has this form:

- kind: a segment that starts with a digit, such as `1` or `01`, for an
  install script, or `e` or `env`, `i` or `init`, `u` or `update`, `r` or
  `remove`, each with optional digits, such as `u0`
- privilege: `user`, `root` or `sudo`, with an optional `-<suffix>`, such as
  `user-local`
- extension: `sh` or `ps1`. Of the install scripts, `pont` runs only the `ps1`
  ones on Windows and only the others elsewhere. Scripts of the other kinds run
  with either extension.

Segments between the condition and the extension are unused. Other files, such
as `eslint.config.ts` or `notes.md`, stay in the module folder and do not run.
`pont` warns about a file whose first segment is a kind and whose name has two
periods, but that has only one of a privilege and an extension above, such as
the backup `0.root.pacman.bak`.

### First segment, order and grouping

> **1**.user.sh

The first segment is used for ordering. If multiple scripts are in one
order, they are considered a **script group**.

The groups run in the order of their numbers, so `2` runs before `10`. Groups
with the same number, such as `01` and `1`, run in byte order of the names.
The scripts of a group, and the init, `e`, update and remove scripts, also run
in byte order of their names, the same in every locale.

The only mechanic related to this are `fallback` scripts, more on that in the
[third segment](#Fallback)

### Second segment, privileges

> 0.**root**.sh

is the privilege and it can be two things:

- user
- root, or `sudo` with the same meaning

No matter whether you run `pont` with sudo or not, if it has to run a `user`
script it will always `sudo` back to `$SUDO_USER` (If it has to) and it will
always `sudo` into `root` (While keeping your environment) if it's running
`root` scripts.

**This makes sure that your `HOME` folder will only contain items owned by you,
and not `root`.**

Under `sudo`, pont runs the following as `$SUDO_USER`, with the `HOME` of that
user:

- the `user` scripts, stow, the module `Makefile` and the hash of a module
- the `mkdir` of a missing stow target, the `git` commands of `-p` and the
  copies of `-y` and `-Y`
- each condition of an entry in `.dependencies` or in a preset
  ([Conditional dependencies](#Conditional-dependencies)), of a
  [module](#Conditional-modules) and in the
  [condition file](#Condition-files) of a `user` script. A shell of that user
  runs it, so it gets only the exported variables. It gets the `SUDO_USER`,
  `SUDO_UID` and `SUDO_GID` of pont.

Under `sudo`, the condition file of a `root` script runs in pont as `root`,
like the script. The `user` and `root` scripts get the `SUDO_USER`, `SUDO_UID`
and `SUDO_GID` of pont too.

> `sudo` will be executed as many time it needs to as I described it above
> most distributions have a timeout enabled by default but if not, prepare
> to write your password in a few times.

In every script, you can also be sure that `.` means the root of that module
as `pont` will `cd` into the module before executing anything.

Using the `-R` or `--skip-root` flags, scripts with `sudo` privileges can be
skipped. The scripts that require a package manager are then also skipped,
unless `--package-manager-scripts` is set.

> If you are on a system where you don't have `root` access, but the programs
> are installed and you only need your configurations, you can set this flag
> permamently in a `pontrc`, and only use the `stow`ing mechanism of `pont`.
> The variable controlling this is `PONT_ROOT_FLAG` and is `1` by default.

### Third segment, condition

> 0.root.**pacman**.sh

While modules can have module dependencies, scripts can also have conditions
which can be executable dependencies and variable dependencies, if prefixed
with `$`. If it is, and that variable is set and not empty, it will be
executed. If it's not prefixed with `$`, it will be checked that
`command -v` returns something for it or not. If yes, it will be executed.

After the `$` comes a variable name, such as `$wsl`. pont reads the value of
that variable. It does not run the segment as code. For another `$` segment,
pont logs an error and skips the script.

> Currently you can only specify 1 dependency on 1 script.

My common usecase for this is checking package managers. So I can have
a separate install script for `pacman` systems, `apt` systems and `xbps`
systems. And each will only execute on their respective platforms.

For variables, it's for things that cant be checked by a simple presence of
an executable. Like if I want to run a script only on `wsl`, or `arch` I can
name my script like `1.user.$wsl.sh`.

#### Fallback

> 0.user.**fallback**.sh

There is an extra special dependency setting called `fallback`, and this is
where `script groups` come into play. A script group is the scripts with the
same ordering segment.

- The `fallback` scripts of a group run only when no other script of the group
  applies.
  - Not applicable: a script that its third segment excludes.
  - Applicable: every other script, also one that fails or that `pont` skips
    as done, such as after `--skip-root` or a condition file that exits with 1.
- A failed script fails the module. The fallbacks of its group do not run.
- When the fallbacks run, their result is the result of the group.

> A usecase for this is the AUR. A lot of packages are available there, so on
> `arch` systems you can probably install anyting using `pacman` or with an
> AUR helper. If that package is only available on AUR, and it can't be
> installed with any other package managers, you can try compile it from
> source or download it using a custom installer script that they provide. Or
> install it with a different program. (Like Rust programs can be installed
> using `cargo install`, or `node` programs with `npm -g`) But instead of
> having a separate script for each system, or a custom script that skips on
> `pacman` systems, just have a `fallback` script.

### Condition files

> 0.root.sh**.condition**

Any script can have a condition file, named `<script>.condition`:

- sourced in a subshell, right before the script. Under `sudo`, a shell of
  `$SUDO_USER` sources the condition file of a `user` script, as
  [Second segment, privileges](#Second-segment,-privileges) describes.
- working directory: the module folder
- variables: same as the scripts, like `$pacman`
- always POSIX `sh`, also for a `.ps1` script

Exit status:

- `0`: run
- `1`: skip, count as done, no [fallback](#Fallback)
- other: skip, count as failed

Example: skip a root script that installs into `/etc` while the installed copy
is up to date, print the diff before the `sudo` prompt:

```sh
# 1.root.sh.condition
[ -r ./resources/example.conf ] || exit 2
[ -e /etc/example.conf ] || exit 0
diff -u /etc/example.conf ./resources/example.conf
case $? in 0) exit 1 ;; 1) exit 0 ;; *) exit 2 ;; esac
```

### Init Scripts

> `init.user.sh`

Scripts starting with `init` instead of the ordering first segment are run
before any other script do. And if it's `user` privileged it will not just
run, but it will be sourced so everything that it defines will be available
later.

A failed init script fails the module. The status of a sourced script is the
status of its `return` or of its last command, so a last line such as
`[ -e x ] && rm x` fails when `x` is missing. A failed `e` script fails a
module that `pont` installs. `pont` also sources the `e` scripts of a module
that it does not install, such as an up to date module, and at `-u` and `-r`.
There, their status changes nothing.

> Thorough every module after that

These scripts are run before [stowing the stow packages](#Stow-packages) so
they can manually create folders that you don't want stow to
[fold](https://www.gnu.org/software/stow/manual/stow.html#Tree-folding).
These are usually folders that you want to interact with from multiple
packages. Like `~/.config/`, `~/.local/bin` or `~/.config/systemd/user`.

> If you're installing two modules, both to stow to the same path, where
> there is no directory, `stow` for the first module would no create a
> directory, just a single, _folded_ symlink. The second module then would
> just not stow.
>
> There is, in theory a [tree unfolding][stow-un] mechanism in `stow`, but it
> didn't work for me. It's maybe just because I can't use it in these
> conditions because it does not know of the original package that put that
> folded symlink there in the first place.

### Flagged scripts

There can also be some special scripts that are not executed during
standard installation. They are identified by their special first segment and
they can be enabled using flags.

#### Remove

> `remove.sudo.sh`

With `-r`, `pont` unstows every **stow package** of the module and removes its
`.tarhash` file, which marks the module uninstalled. With `-rr`, it also runs
the remove scripts first, those whose first segment is `r` or `remove`.

`-r` also removes an installed module whose
[`.condition`](#Conditional-modules) fails. pont sources the user `e` scripts
of such a module before the unstow, although the condition fails. They can set
the targets of its stow packages. Its root and sudo `e` scripts and, with
`-rr`, its remove scripts do not run. A syntax error in `.condition` leaves the
module installed.

#### Update

> `update.sudo.sh`

using the `-u` flag, scripts with `update` as their first segment will be run.
Non installed modules can't be updated. This won't expand the dependency graph
and only the mentioned modules will be updated. You can force expanding with
the `-e` flag after the `-u` though to update every dependency too.

## Config files

There are some files that are used for configuration but they are really
simple and do not follow a common format

### Makefiles

> This is meant for simpler modules where `root` is not needed and direct
> dependencies are not used. For more granular installation (while it can be
> implemented inside the `Makefile`) the regular
> [Installation scripts](#Installation-scripts) are much easier to use.

Makefiles provide an alternative mode of installing a module: `pont` runs
`make` with its default target. If there is a `Makefile` in the module, it will
be executed when running makefiles are enabled. (It is by default)

They only run when the module has no installation scripts, and they are always
executed using `user` privileges. A failed `make` fails the module, and so does
a missing `make`.

### Dependencies

> .dependencies

This file lists all the dependencies the module has, one on each line. A
comment starts at a `#` that begins a word, as in `sh`. That is a `#` after a
blank or one of `;&|()<>`, not after a backslash and not in quotes, backticks,
`$(...)` or `${...}`. `a#b`, `"a #b"`, `${#x}` and `$(x)#y` keep their `#`.
Limits: each line is read on its own, and pont does not parse inside `$(...)` or
`${...}`, so quotes nested in a quoted `$(...)` or an unbalanced `(`, `{` or `)`
in one can still misplace a comment. Blanks (spaces, tabs and carriage returns)
at either end of a line are ignored. A line that is empty after that is skipped.
Every other line is a dependency and the first word can be the name of a
[module](#Dotmodules) if its not prefixed with anything. It can also be a
[tag](#Tags) if prefixed with `:` or a [preset](#Presets)
if with `+`. More about those in their own sections.

> The same format is used in presets too

#### Dependency resolvment

> Simple [DFS](https://en.wikipedia.org/wiki/Depth-first_search)

When installing a module, first every single dependency it has will be
installed before. **It avoids circular dependencies**: it expands each module,
preset or tag at its first entry whose condition holds, and skips its later
entries, whatever their condition. A preset or tag that is still expanding
counts as expanded, so a member that depends on its own preset or tag does not
wait for the other members.

> Using the `-sm` or `--show-modules` flag, instead of installing (can be
> turned back on) you only get the list of modules that are gonna be
> executed

##### Base modules

Modules listed in the `PONT_BASE_MODULES` variable (space separated) are always
treated as selected. This can be used to define global dependencies.
Base modules are placed at the beginning of selected modules, so they are
executed earlier.

#### Conditional dependencies

Dependencies and preset entries can be conditional. Put a `?` after the entry.
Everything after the first `?`, up to a comment, is shell code by design.
`pont` runs it in a subshell (under `sudo`, in a shell of `$SUDO_USER` as
[Second segment, privileges](#Second-segment,-privileges) describes) and keeps
the entry when its exit status is `0`.

`pont` runs `?` entry conditions whenever it resolves entries, including
listings such as `-eL` or `-nL` and dry runs with `-d` (`--dry`):

- full expansion (`-e`, `-a`, `-i`, `-o`, `-Y` and the default queue when no
  action is given): entries in `.dependencies` and presets, plus selected
  arguments and `PONT_BASE_MODULES` (unless `-b` is set) for `-e`, `-Y` and no
  action
- abstract-only expansion (`-n`, `-f` and the default expansion of `-x`, `-u`,
  `-r` and `-y` unless `PONT_DEFAULT_EXPANSION_ACTION` is changed): preset
  entries and conditional arguments

Only resolve trusted dotfiles and module trees. On a syntax error in the
condition, `pont` logs an error, skips the entry and exits with `1` at the end
of the run.

An example usecase for this would be the counterpart of the
[fallback section](#Fallback). There I defined how that module should build
in case no other install scripts can install it. With conditional dependencies
I can also list those that are required only for the fallback, only when
the fallback will actually run. If a rust program can be installed with
`pacman` on arch based systems and on any other systems you want to use
`cargo` you'll end up with 2 install scripts like so:

```sh
0.root.pacman.sh
0.user.cargo.sh
```

and at least one dependency entry:

```sh
rust ? [ ! $pacman ]
```

This tells `pont` only install the `rust` module while installing this module
when there is no `pacman` available.

> There are some pre calculated variables for these use-cases but you can use
> anything, and you can expand it with your `pontrc` as it will be sourced from
> `pont`

Some of them:

```sh
# Package managers
pacman
apt
xbps
# Init systems
systemd
# Distributions
distribution # name in /etc/os-release
arch # if distribution = 'Arch Linux', and so on
void
debian
ubuntu
fedora
```

#### Conditional modules

> .condition

Sometimes a module doesn't makes sense in an environment, but is used by
many others as a non-essential dependency. In a headless environment like
`wsl`, fonts are like this. It makes no sense to install fonts in `wsl`. But
some of your modules might end up depending on them for convinience.

Instead of marking each dependency with a condition, the module itself can be.
For this, create a file name `.condition` in the modules root. Its lines, with
comments and the blanks at either end removed as in
[`.dependencies`](#Dependencies), run as shell code in a subshell before
executing anything in the module, under `sudo` in a shell of `$SUDO_USER`. So
not even `init` will run if `.condition` is false. `.condition` runs during
`-x` (or the default install action), `-u` and `-r`, including with `-d`
(`--dry`). [Remove](#Remove) describes how `-r` handles an installed module
whose `.condition` fails. On a syntax error in `.condition`, `pont` logs an
error and skips the module.

### Tags

> .tags

Each line defines a tag. Comments and the blanks at either end of a line are
removed as in [`.dependencies`](#Dependencies).
This is used to define a module group on module level.

Tags can be installed using the `:` prefix like so:

```sh
pont :shell
```

This will install every module that has a `.tags` file with the line `shell`.

Tags can appear both in `.dependencies` files and in preset files.

### Listing available tags

Available tags can be listed and `sort`ed using the `-T` or `--list-tags`
flags. These flag makes `pont` immediately exit.

```sh
pont -T
```

## Stow packages

Every directory directly in a module that ends with `.<MODULE_NAME>` is
a stow package.

> So in a module named `zsh`, the `.zsh` directory is a stowable package.

Just like scripts, stow package names are too divided by periods into segments.
The last one as mentioned is for marking a directory as a stow package.

### First segment, target

By default, stow packages will be stowed to `PONT_TARGET` (can be overriden
in a `pontrc` file) which is just `HOME` by default.

To make stowing more dynamic, stow modules can have variables before the `.`
in their names. These variables will then be expanded. If it's an absolute
path it will be treated as such (Ignoring `PONT_TARGET`) but if its a relative
path (it doesn't start with `/`) it will be appended after `PONT_TARGET`.
This path then will be used as the final target to stow to. If the variable is
empty or not exported, or the first segment is not a variable name, pont does
not stow the package. The module then fails like a module whose stow fails.

> This variable can be set in the `init` script too if you wan't to be module
> specific. These scripts are run before stowing and everything they define
> is available during the installation of the module.

### Second segment, condition

The second segment can be a variable condition (`$var` or `!$var`) or a command
name:

- `$var`: matches when `var` is set and not empty.
- `!$var`: matches when `var` is unset or empty, such as
  `XDG_CONFIG_HOME.!$wsl.example`.
- Other segment: matches when `command -v` finds the command, except for
  `systemctl` on WSL.

On both stow and `-r`, `pont` skips packages whose condition does not match. A
variable name comes after `$` or `!$`, as after `$` in script names. For any
other `$` or `!$` segment, `pont` logs an error and skips the package.

## Presets

Presets are standalone dependency files without anything to install.
They have to have the extension in `$PONT_PRESET_EXTENSION`, by default
`.preset`. They are searched under `$PONT_PRESETS_HOME`, by default the
`presets` directory in your dotfiles directory, subdirectories included.

They can handle everything a normal dependency file can.

You can reference a preset with the `+` prefix. If you have a preset called
`shells.preset`, you can install it like so:

```sh
pont +shells
```

Presets can be included in other presets and dependency files the same way

`.dependencies`

```sh
# this modules dependencies are all the shells I'm using
+shells
# and my vim setup
vim
```

### Listing available presets

Available presets can be listed and `sort`ed using the `-P` or
`--list-presets` flags. These flags makes `pont` immediately exit.

```sh
pont -P
```

## Tips and Tricks

### Junction modules and presets

Having a dependency list, (A preset or a module with a .dependencies file)
if you have a condition for each entry so that they are mutually exclusive,
you can create an entity thats sole purpose is to conditionally redirect
the dependency resolution.

One such usecase would be to have a base `sys` module/preset that has
dependencies on platform specific modules like `sys-debian`, `sys-arch` etc,
with conditions so that they only run on their respective platforms.

> You can further simplify it be having `.condition` files in the modules,
> which is a stronger assurance that the module will only be installed on
> the correct platform. In this case the junction dependency list doesn't
> even need conditions!

Then, other modules only have to reference this on entity, it will be resolved
to the correct one.

## Troubleshooting

### Scripts

If a script doesn't want to run, check if it has execute permissions.

```sh
stat script.sh
# or
ls -l script.sh
```

Or let `pont` automatically fix them by using the `-X` or
`--toggle-fix-permissions` flags. **Or** by setting the
`PONT_FIX_PERMISSIONS=` variable manually to `1` in your environment or
`pontrc` file. It runs before non-pull actions (not before `-p`) and updates
executed module `.sh` scripts and `*.(sh|zsh|bash|fish|dash)` files starting
with `#!` that lack owner execute permission. Sourced shell files without `#!`
stay untouched. Subfolders with their own `.git`, such as submodules, are
skipped; set those modes in their own repository.

## Far plans

Once it's done, I might do a Rust rewrite for easier implementation of
paralell execution while respecting the dependency tree.
Which could be done in a script too but having all of the outputs and logs
managed would be hard. The dotmodule "specification" won't really change,
but it can expand.

[stow-un]: https://www.gnu.org/software/stow/manual/stow.html#Tree-unfolding
