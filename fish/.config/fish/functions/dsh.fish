function dsh --description 'Run DeepSeek Harness from the shiguredo fork checkout (--check updates and rebuilds first)'
    # The fork is not published to npm and its branch is force-pushed on every
    # upstream rebase, so scripts/dsh-fork.sh follows the branch, rebuilds it
    # and runs the built CLI in the current directory.
    set -l root $MISE_GLOBAL_CONFIG_ROOT
    if test -z "$root"
        echo "dsh: MISE_GLOBAL_CONFIG_ROOT is not set; cannot locate the dotfiles repository" >&2
        return 1
    end
    set -l script "$root/scripts/dsh-fork.sh"
    if not test -f "$script"
        echo "dsh: $script not found" >&2
        return 1
    end

    bash "$script" $argv
end
