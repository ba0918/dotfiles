function apu --description 'Update the user-scope apm skills through scripts/apm-sync.sh'
    # A bare `apm update -g` moves the commit pins to the newest upstream
    # release tag and fails on skills linked to a local checkout
    # (~/.config/dotfiles/apm-dev-skills). apm-sync.sh updates only the
    # unpinned entries by name and leaves the dev-linked skills out.
    set -l root $MISE_GLOBAL_CONFIG_ROOT
    if test -z "$root"
        echo "apu: MISE_GLOBAL_CONFIG_ROOT is not set; cannot locate the dotfiles repository" >&2
        return 1
    end
    set -l script "$root/scripts/apm-sync.sh"
    if not test -f "$script"
        echo "apu: $script not found" >&2
        return 1
    end

    bash "$script"
end
