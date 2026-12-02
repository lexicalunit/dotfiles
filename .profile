# .profile

INTERACTIVE=false
if [[ $- == *i* ]]; then
    INTERACTIVE=true
fi

################################################################################
# setup paths and env
################################################################################
export PATH=""

# Allow OS X tool to discover typical PATH items first, if possible.
if [[ -e /usr/libexec/path_helper ]]; then
    eval "$(/usr/libexec/path_helper -s)"
else
    test -d /usr/bin && PATH="$PATH:$_"
    test -d /bin && PATH="$PATH:$_"
    test -d /usr/sbin && PATH="$PATH:$_"
    test -d /sbin && PATH="$PATH:$_"
    test -d /usr/local/bin && PATH="$PATH:$_"
    test -d /opt/X11/bin && PATH="$PATH:$_"
fi

# Export currently built PATH so the rest of this script has access to them.
# (path_helper already exported them above, running it again changes nothing.)
export PATH
export MANPATH

ARCH="$(arch)"
export ARCH

# Homebrew puts i386 binaries in /usr/local and arm64 in /opt/homebrew,
# So if we're using arm64 we need to make sure that /opt/homebrew/bin
# comes first in PATH so that the correct binaries are picked up first.
if [[ $ARCH == "arm64" ]]; then
    test -d /opt/homebrew/bin && PATH="$_:$PATH"
fi

# Make sure Homebrew utilities override system utilities.
if type brew >/dev/null 2>&1; then
    BREW_PREFIX="$(brew --prefix)"
    test -d "$BREW_PREFIX/bin" && PATH="$_:$PATH"
    test -d "$BREW_PREFIX/sbin" && PATH="$_:$PATH"

    BREW_COREUTILS_PREFIX="$BREW_PREFIX/opt/coreutils"
    if [[ -d $BREW_COREUTILS_PREFIX ]]; then
        test -d "$BREW_COREUTILS_PREFIX/libexec/gnubin" && PATH="$_:$PATH"
        test -d "$BREW_COREUTILS_PREFIX/libexec/gnuman" && MANPATH="$_:$MANPATH"
    fi

    export PATH
    export MANPATH
    export PYTHONPATH
    export BREW_PREFIX

    # ensure that brew installed `expect` functions correctly
    export TCLLIBPATH="$BREW_PREFIX/lib"

    # rustup is keg-only, its cargo and rustc have to be put on PATH explicitly
    test -d "$BREW_PREFIX/opt/rustup/bin" && PATH="$_:$PATH"

    # go compiler, packages installed by `brew bundle` go into the default GOPATH (~/go)
    test -d "$BREW_PREFIX/opt/go/libexec/bin" && PATH="$PATH:$_"
fi
test -d "$HOME/go/bin" && PATH="$PATH:$_"

# Add specific application paths, such as Python, etc...
test -d "$HOME/.cargo/bin" && PATH="$PATH:$_"
test -d "$HOME/.ghcup/bin" && PATH="$PATH:$_"
test -d "$HOME/.local/bin" && PATH="$PATH:$_"
test -d /usr/local/lib/pkgconfig && PKG_CONFIG_PATH="$_:$PKG_CONFIG_PATH"

# Add npm dev installed dependencies per project
PATH="node_modules/.bin:$PATH"

# Visual Studio Code
test -d "/Applications/Visual Studio Code.app/Contents/Resources/app/bin" && PATH="$PATH:$_"

# Bun
[ -s "$HOME/.bun/_bun" ] && source "$HOME/.bun/_bun"
if [[ -d "$HOME/.bun" ]]; then
    export BUN_INSTALL="$HOME/.bun"
    PATH="$BUN_INSTALL/bin:$PATH"
fi

# User utilities
test -d "$HOME/bin" && PATH="$_:$PATH"

# Docker
export PATH="$PATH:$HOME/.docker/bin"

export PATH
export PYTHONPATH
export PKG_CONFIG_PATH

USER="$(whoami)"
PLATFORM="$(uname)"
export USER
export PLATFORM

# Ensure utilities are running
command -v mise >/dev/null 2>&1 && eval "$(mise activate "${ZSH_VERSION:+zsh}${BASH_VERSION:+bash}")"

################################################################################
# interactive settings
################################################################################
if $INTERACTIVE; then

    # print timestamp and given message
    _interactive_log() {
        echo "$(date +%H:%M:%S.%N) - $*"
    }

    set -o emacs

    ################################################################################
    # setup tinted-shell -- https://github.com/tinted-theming/tinted-shell
    ################################################################################
    # The theme is remembered in ~/.config/tinted-theming, change it with set_theme.
    _interactive_log "setting up tinted-shell"
    BASE16_SHELL_PATH="$HOME/.config/tinted-theming/tinted-shell"
    BASE16_THEME_DEFAULT="solarized-light"
    # Export the theme's colors so the hooks can theme delta and fzf to match.
    BASE16_SHELL_ENABLE_VARS=1
    # shellcheck disable=SC1091
    [ -n "$PS1" ] && [ -s "$BASE16_SHELL_PATH/profile_helper.sh" ] && source "$BASE16_SHELL_PATH/profile_helper.sh"

    ################################################################################
    # terminal history
    ################################################################################
    HISTFILE="$HOME/.$(basename "$SHELL")_history.$(uname -s)"
    export HISTFILE
    export HISTCONTROL=ignoredups:erasedups
    export TERMINAL_HISTORY_SIZE="100000"
    export HISTSIZE="$TERMINAL_HISTORY_SIZE"
    export HISTFILESIZE="$TERMINAL_HISTORY_SIZE"
    export SAVEHIST="$TERMINAL_HISTORY_SIZE"

    ################################################################################
    # direnv setup
    ################################################################################
    if command -v direnv >/dev/null 2>&1; then
        _interactive_log "setting up direnv"
        eval "$(direnv hook "${ZSH_VERSION:+zsh}${BASH_VERSION:+bash}")"
    fi

    ################################################################################
    # setup terminal colors and editors
    ################################################################################
    # setup editors (default to vim)
    export EDITOR=vim
    export CVSEDITOR=vim
    export XEDITOR=vim
    export IGNOREEOF=0
    alias e='vim . '
    alias edit='vim '
    ew() { type "$1" >/dev/null 2>&1 && vim "$(command -v "$1")"; }
    if type code >/dev/null 2>&1; then
        alias e='code -a . '
        alias edit='code '
        ew() { type "$1" >/dev/null 2>&1 && code "$(command -v "$1")"; }
    elif type subl >/dev/null 2>&1; then
        alias e='subl -a . '
        alias edit='subl '
        ew() { type "$1" >/dev/null 2>&1 && subl "$(command -v "$1")"; }
    fi

    vman() { man "$@" | col -bx | vim -; }

    # setup man
    export LESS_TERMCAP_mb=$'\E[01;31m'
    export LESS_TERMCAP_md=$'\E[01;31m'
    export LESS_TERMCAP_me=$'\E[0m'
    export LESS_TERMCAP_se=$'\E[0m'
    export LESS_TERMCAP_so=$'\E[01;44;33m'
    export LESS_TERMCAP_ue=$'\E[0m'
    export LESS_TERMCAP_us=$'\E[01;32m'

    export CHTSH_QUERY_OPTIONS="style=lovelace"

    ################################################################################
    # setup aliases and functions
    ################################################################################
    alias g='open -na "GitKraken" --args -p $(pwd) '
    alias bc='bc -l '
    alias profile='valgrind --tool=callgrind --dump-instr=yes --simulate-cache=yes --collect-jumps=yes '
    alias memcheck='valgrind --tool=memcheck --leak-check=yes -show-reachable=yes -fno-inline --logfile=memcheck.log '
    alias pygmentize='pygmentize -O bg=dark'
    fa() {
        local PARAMS PARAM
        local INCLUDE_TESTS=0
        for PARAM in "$@"; do
            if [[ $PARAM == "--tests" ]]; then
                INCLUDE_TESTS=1
            else
                PARAMS="${PARAMS} \"${PARAM}\""
            fi
        done
        if [[ $INCLUDE_TESTS == "0" ]]; then
            PARAMS="${PARAMS} -g '!**/tests'"
        fi
        run rg \
            --type-not svg \
            --trim \
            --sort modified \
            --smart-case \
            --pretty \
            --hidden \
            --max-columns "$(stty size | cut -d' ' -f2)" "${PARAMS}"
    }
    alias ltr='ls -l -tmodified -snew '
    alias pm='porsmo '

    if type npm >/dev/null 2>&1; then
        linked() {
            npm ls -g --depth=0 --link=true "$@" 2>/dev/null
        }
    fi

    # git shortcuts
    alias s='git s -u '

    # This ipython alias prevents `ipython notebook` from working correctly.
    # alias ipython='ipython --no-banner --no-confirm-exit '

    if type ncftp >/dev/null 2>&1; then alias ftp='ncftp '; fi
    if type share >/dev/null 2>&1; then alias shares='share '; fi
    if type htop >/dev/null 2>&1; then alias top='htop '; fi

    alias ssh='ssh -C '                                                # use compression over ssh connections
    /usr/bin/ssh-add --apple-load-keychain >/dev/null 2>&1           # load ssh keys from keychain

    fuck() {
        if die "$1"; then
            echo
            echo " (╯°□°）╯︵$(echo "$1" | flip 2>/dev/null)"
            echo
        fi
    }

    lw() {
        local LOC
        local FINFO
        local REAL
        LOC="$(command -v "$1")"
        echo "$LOC"
        FINFO="$(file -h "$LOC")"
        if [[ $FINFO =~ "symbolic link to" ]]; then
            # shellcheck disable=SC2001
            SYLOC="$(echo "$FINFO" | sed 's@.*symbolic link to\s*\(.*\)@\1@')"
            if [[ $SYLOC != /* ]]; then
                LOC="$(dirname "$LOC")/$SYLOC"
            else
                LOC="$SYLOC"
            fi
            echo "$LOC"
            if type realpath >/dev/null 2>&1; then
                REAL="$(realpath "$LOC")"
                if [[ $REAL != "$LOC" ]]; then
                    echo "$REAL"
                fi
            fi
        fi
    }

    # shellcheck disable=SC2120
    hist() {
        if [[ $SHELL =~ "zsh" ]]; then
            if [[ -n $* ]]; then
                history 1 | grep -E "^\\s*[0-9]*\\s*.*$*.*$"
            else
                history 1
            fi
        elif [[ $SHELL =~ "bash" ]]; then
            history | grep -E "^\\s*[0-9]*\\s*.*$*.*$"
        fi
    }

    # use gnu-sed if available
    if type gsed >/dev/null 2>&1; then
        alias sed='gsed '
    fi

    # shellcheck source=.docker_functions
    # shellcheck disable=SC1091
    test -f "$HOME/.docker_functions" && source "$_"

    ################################################################################
    # source any local configuration files
    ################################################################################
    IFS=$'\n'
    [[ -n $ZSH_VERSION ]] && unsetopt nomatch
    for I in $(/bin/ls -1 ~/.profile_* 2>/dev/null); do
        _interactive_log "sourcing $(basename "$I")"
        # shellcheck source=$I
        # shellcheck disable=SC1091
        source "$I"
    done
    [[ -n $ZSH_VERSION ]] && setopt nomatch
    IFS=' '

    ################################################################################
    # setup shell_control
    ################################################################################
    # shellcheck source=.shell_control
    # shellcheck disable=SC1091
    source "$HOME/.shell_control" || echo "$(tput bold)error: ~/.shell_control not installed!$(tput sgr0)" >&2

    ################################################################################
    # python environment
    ################################################################################
    # The default python and global virtualenv (~/.venv) are provided by mise,
    # see ~/.config/mise/config.toml and the `equip python` step.
    _interactive_log "setting up python environment"
    test -f "$HOME/.pythonrc.py" && PYTHONSTARTUP="$_"

    export PYTHONSTARTUP
    export VIRTUAL_ENV_DISABLE_PROMPT=1

    ################################################################################
    # general environment setup
    ################################################################################
    _interactive_log "setting up envrionment"

    # Override prezto's grep configuration; nocorrect only exists in zsh.
    if [[ -n $ZSH_VERSION ]]; then
        alias grep='nocorrect grep --color=auto'
    else
        alias grep='grep --color=auto'
    fi
    export GREP_COLOR='1;35;40'

    # I hate autocorrection in CLI, disable it because prezto enables it.
    [[ -n $ZSH_VERSION ]] && alias cd='nocorrect cd'

    # Finally setup ls to ensure we override any aliases, like from prezto.
    if command gls >/dev/null 2>&1; then
        # GNU ls writes file://<hostname>/path links, which Ghostty 1.4 blocks
        # (ghostty-org/ghostty#14368). Rewrite them to file:///path on a tty.
        _gls_hyperlinked() {
            if [ -t 1 ]; then
                gls -hF --color=always --hyperlink=always -C -w "${COLUMNS:-$(tput cols)}" "$@" \
                    | sed "s|file://$(hostname)/|file:///|g"
            else
                gls -hF --color=auto "$@"
            fi
        }
        alias ls='_gls_hyperlinked '
        alias ll='ls -l '
    else
        alias ls='ls -hF --color=auto '
        alias ll='ls -l '
    fi
    if type dircolors >/dev/null 2>&1; then
        eval "$(dircolors -b "$HOME/.dircolors" 2>/dev/null)" # sets LS_COLORS
    fi

    # zoxide jumps to frequently used directories; it replaces fasd.
    if command -v zoxide >/dev/null 2>&1; then
        eval "$(zoxide init "${ZSH_VERSION:+zsh}${BASH_VERSION:+bash}")"
        alias zz='zi'                       # cd with interactive selection
        alias d='zoxide query --list'       # list directories by frecency
        alias sd='zoxide query --interactive' # interactive directory selection
    fi
    alias l='ls '
    export CLICOLOR=1

    # st was SourceTree, muscle memory is strong
    alias st='g '

fi # if $INTERACTIVE

# Make sure user utilities always take precedence
test -d "$HOME/bin" && PATH="$_:$PATH"
export PATH
