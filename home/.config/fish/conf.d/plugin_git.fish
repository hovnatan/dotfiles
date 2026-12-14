# jhillyerd/plugin-git: the git abbreviations (gst, gco, gp, ...) and the
# functions behind some of them (gwip, gbda, ...). Vendored in
# ../vendor/plugin-git, unmodified: upstream's functions/ and LICENSE at commit
# 85d692987aabbb4018d1c38d528b7a154d6aae3f. Bump it by replacing those files
# with a newer commit's and the sha here.

# Right after our own functions, so one in ../functions overrides the plugin's.
set -l user_functions (contains -i -- $__fish_config_dir/functions $fish_function_path)
if test -z "$user_functions"
    echo "plugin_git.fish: $__fish_config_dir/functions missing from fish_function_path; git abbreviations not loaded" >&2
    return 1
end
set fish_function_path $fish_function_path[1..$user_functions] $__fish_config_dir/vendor/plugin-git/functions $fish_function_path[(math $user_functions + 1)..]

__git.init
