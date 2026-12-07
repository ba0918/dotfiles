function mui --description 'Pull dotfiles, then run mise up --interactive'
    # Upgrading on a machine that has not pulled regenerates lock directories
    # that another machine already pushed, and the next pull then stops on
    # untracked files. Pull first so only versions not yet in mise.lock remain.
    set -l root $MISE_GLOBAL_CONFIG_ROOT
    if test -z "$root"
        echo "mui: MISE_GLOBAL_CONFIG_ROOT is not set; cannot locate the dotfiles repository" >&2
        return 1
    end
    if not git -C "$root" rev-parse --is-inside-work-tree >/dev/null 2>&1
        echo "mui: $root is not a git work tree" >&2
        return 1
    end

    if not git -C "$root" pull --ff-only
        echo "mui: git pull --ff-only failed in $root; resolve it before upgrading" >&2
        return 1
    end

    mise up --interactive $argv
end
