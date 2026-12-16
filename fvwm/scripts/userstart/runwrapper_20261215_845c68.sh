#!/usr/bin/env bash

# Variables to store values - initialize from environment first
COMMAND="${FCR_COMMAND:-}"          # From FCR_COMMAND env var or -e option
declare -a PARAMS=()                # From FCR_PARAMS env var or -p options
declare -a VARIABLES=()             # From FCR_VARS env var or -v options
FLAG_VALUE="${FCR_FLAG:-}"          # From FCR_FLAG env var or -f option

# Debug function
debug_msg() {
    if [[ -n "$FVWMCRYSTAL_DEBUG" ]]; then
        local msg="$1"
        if [[ -n "$FVWM3_LOGFILE" ]]; then
            echo "[DEBUG] $(date '+%Y-%m-%d %H:%M:%S') $msg" >> "$FVWM3_LOGFILE"
        else
            echo "[DEBUG] $msg" >&2
        fi
    fi
}

# Error function with debug logging
error_msg() {
    local msg="Error: $1"
    echo "$msg" >&2
    
    # Also log to debug if enabled
    if [[ -n "$FVWMCRYSTAL_DEBUG" ]]; then
        if [[ -n "$FVWM3_LOGFILE" ]]; then
            echo "[ERROR] $(date '+%Y-%m-%d %H:%M:%S') $msg" >> "$FVWM3_LOGFILE"
        else
            debug_msg "$msg"
        fi
    fi
}

# Function to check if command exists and is executable
validate_command() {
    local cmd="$1"
    
    if [[ -z "$cmd" ]]; then
        debug_msg "No command to validate"
        return 0  # No command is valid (for modes without -e)
    fi
    
    debug_msg "Validating command: '$cmd'"
    
    # Case 1: Absolute path
    if [[ "$cmd" =~ ^/ ]]; then
        debug_msg "Command is absolute path: $cmd"
        if [[ -x "$cmd" ]]; then
            debug_msg "Absolute path command is executable"
            return 0
        else
            error_msg "Command '$cmd' (absolute path) is not executable or doesn't exist"
            return 1
        fi
    fi
    
    # Case 2: Command name - search in PATH
    debug_msg "Command is name, searching in PATH"
    
    # Check if it contains slashes (relative path)
    if [[ "$cmd" =~ / ]]; then
        # It's a relative path like ./script or dir/command
        if [[ -x "$cmd" ]]; then
            debug_msg "Relative path command is executable"
            return 0
        else
            error_msg "Command '$cmd' (relative path) is not executable or doesn't exist"
            return 1
        fi
    fi
    
    # Pure command name - check in PATH
    if command -v "$cmd" >/dev/null 2>&1; then
        # Found in PATH, now check if it's executable
        local cmd_path=$(command -v "$cmd")
        if [[ -x "$cmd_path" ]]; then
            debug_msg "Command found in PATH: $cmd_path"
            return 0
        else
            error_msg "Command '$cmd' found in PATH at '$cmd_path' but is not executable"
            return 1
        fi
    else
        error_msg "Command '$cmd' not found in PATH"
        return 1
    fi
}

# Function to parse environment variable strings into arrays
parse_env_vars() {
    # Parse FCR_PARAMS if set
    if [[ -n "${FCR_PARAMS:-}" ]]; then
        debug_msg "Parsing FCR_PARAMS: '$FCR_PARAMS'"
        # Use a delimiter that won't appear in arguments
        IFS='|' read -ra PARAMS <<< "$FCR_PARAMS"
        debug_msg "Parsed ${#PARAMS[@]} parameters from FCR_PARAMS"
    fi
    
    # Parse FCR_VARS if set
    if [[ -n "${FCR_VARS:-}" ]]; then
        debug_msg "Parsing FCR_VARS: '$FCR_VARS'"
        IFS='|' read -ra VARIABLES <<< "$FCR_VARS"
        debug_msg "Parsed ${#VARIABLES[@]} variables from FCR_VARS"
    fi
}

# Function to parse -f string into parts for FvwmCommand
parse_f_string() {
    local f_string="$1"
    
    # Reset global variables
    FVWM_CMD_PARTS=()
    FVWM_CMD_REMAINING=""
    
    # If string doesn't contain spaces, it's simple
    if [[ ! "$f_string" =~ [[:space:]] ]]; then
        FVWM_CMD_PARTS=("$f_string")
        return
    fi
    
    # Try to parse the string
    local remaining="$f_string"
    local part=""
    
    while [[ -n "$remaining" ]]; do
        # Check if it starts with a quote
        if [[ "$remaining" =~ ^\"([^\"]*)\"(.*)$ ]]; then
            # Quoted part
            part="${BASH_REMATCH[1]}"
            remaining="${BASH_REMATCH[2]}"
            FVWM_CMD_PARTS+=("$part")
        elif [[ "$remaining" =~ ^\'([^\']*)\'(.*)$ ]]; then
            # Single-quoted part
            part="${BASH_REMATCH[1]}"
            remaining="${BASH_REMATCH[2]}"
            FVWM_CMD_PARTS+=("$part")
        elif [[ "$remaining" =~ ^([^[:space:]]+)[[:space:]]*(.*)$ ]]; then
            # Unquoted word
            part="${BASH_REMATCH[1]}"
            remaining="${BASH_REMATCH[2]}"
            FVWM_CMD_PARTS+=("$part")
        else
            # Last part
            FVWM_CMD_PARTS+=("$remaining")
            break
        fi
        
        # Trim leading spaces
        remaining="${remaining#"${remaining%%[![:space:]]*}"}"
    done
    
    # If we have at least 2 parts, the first is the FvwmCommand, rest are its args
    if [[ ${#FVWM_CMD_PARTS[@]} -ge 2 ]]; then
        # The first part is the main command
        local main_cmd="${FVWM_CMD_PARTS[0]}"
        # The rest are its arguments
        local fvwm_args=("${FVWM_CMD_PARTS[@]:1}")
        
        # Reconstruct FVWM_CMD_PARTS with just the main command
        FVWM_CMD_PARTS=("$main_cmd")
        
        # Store the remaining as a string to be added to INNER_STRING
        FVWM_CMD_REMAINING="${fvwm_args[*]}"
    fi
}

# Usage function
usage() {
    cat << 'EOF'
Usage: $0 -f string [-e "command"] [-p "param"]... [-v "variable"]...
   OR: Set environment variables and run without arguments:
       FCR_FLAG=string FCR_COMMAND=cmd FCR_PARAMS="p1|p2|p3" FCR_VARS="var1=val1|var2=val2" $0

Modes of operation:

1) SHELL MODE (-f 0 or FCR_FLAG=0): Execute command through shell
   -e/FCR_COMMAND is MANDATORY in this mode
   Format: Exec exec [env VAR=value ...] command [param ...]
   
   Examples:
     Command line: $0 -f 0 -e firefox -v "DISPLAY=:0" -p "https://example.com"
     Env vars:    FCR_FLAG=0 FCR_COMMAND=firefox FCR_VARS="DISPLAY=:0" FCR_PARAMS="https://example.com" $0
     Output: Exec exec env 'DISPLAY=:0' firefox 'https://example.com'

2) FVWM COMMAND MODE (-f string or FCR_FLAG=string, no -e/FCR_COMMAND): 
   Execute FvwmCommand or function
   Format: FvwmCommand "command [args ...] [param ...]"
   
   Examples:
     Command line: $0 -f "Module FvwmPager 0 2"
     Env vars:    FCR_FLAG="Module FvwmPager 0 2" $0
     Output: FvwmCommand "-Module FvwmPager 0 2"

3) COMBINED MODE (-f string + -e): Execute external command via FvwmCommand
   Format: FvwmCommand "fvwm_cmd [args ...] [env VAR=value ...] command [param ...]"
   
   Examples:
     Command line: $0 -f 'AT "Firefox"' -e firefox -p "https://example.com"
     Env vars:    FCR_FLAG='AT "Firefox"' FCR_COMMAND=firefox FCR_PARAMS="https://example.com" $0
     Output: FvwmCommand "AT \"Firefox\" firefox https://example.com"

Environment Variables (alternative to command-line arguments):
  FCR_FLAG     Same as -f option
  FCR_COMMAND  Same as -e option  
  FCR_PARAMS   Parameters separated by | (same as multiple -p options)
  FCR_VARS     Environment variables separated by | (same as multiple -v options)

Command-line options (override environment variables):
  -f VALUE   Mode flag (required). Use '0' for shell mode, any string for FvwmCommand
  -e COMMAND Command to execute (mandatory for -f 0, optional otherwise)
  -p PARAM   Parameter (can be used multiple times)
  -v VAR=VAL Environment variable (can be used multiple times, only with -e)

Debug: Set FVWMCRYSTAL_DEBUG=1 to enable debug messages
       Set FVWM3_LOGFILE to redirect debug output to a file

For FVWM/Piperead usage, environment variables are recommended to avoid quoting issues.
Example in Startup3:
  FCR_FLAG='AT "My App"' FCR_COMMAND=firefox FCR_PARAMS="https://example.com" ${runwrapper}
EOF
    exit 1
}

# Parse environment variables first
parse_env_vars

# Process command line arguments (override environment variables)
while [[ $# -gt 0 ]]; do
    case $1 in
        -e)
            if [[ $# -lt 2 ]]; then
                error_msg "-e requires a parameter"
                usage
            fi
            if [[ -n "$COMMAND" ]]; then
                error_msg "-e can only be specified once"
                usage
            fi
            COMMAND="$2"
            shift 2
            ;;
        -p)
            if [[ $# -lt 2 ]]; then
                error_msg "-p requires a parameter"
                usage
            fi
            PARAMS+=("$2")
            shift 2
            ;;
        -v)
            if [[ $# -lt 2 ]]; then
                error_msg "-v requires a parameter"
                usage
            fi
            VARIABLES+=("$2")
            shift 2
            ;;
        -f)
            if [[ $# -lt 2 ]]; then
                error_msg "-f requires a parameter"
                usage
            fi
            FLAG_VALUE="$2"
            shift 2
            ;;
        --help|-h)
            usage
            ;;
        *)
            error_msg "Invalid argument $1"
            usage
            ;;
    esac
done

# Validate mandatory options
if [[ -z "$FLAG_VALUE" ]]; then
    error_msg "-f/FCR_FLAG option is mandatory"
    usage
fi

# Validate that -e is mandatory when -f is "0"
if [[ "$FLAG_VALUE" == "0" ]] && [[ -z "$COMMAND" ]]; then
    error_msg "-e/FCR_COMMAND option is mandatory when -f is '0' (shell mode)"
    usage
fi

# Forbid -v option when -f is not "0" and no -e is given
if [[ "$FLAG_VALUE" != "0" ]] && [[ ${#VARIABLES[@]} -gt 0 ]] && [[ -z "$COMMAND" ]]; then
    error_msg "-v/FCR_VARS option cannot be used with -f string when no -e/FCR_COMMAND option is given"
    usage
fi

debug_msg "Configuration: -f='$FLAG_VALUE' -e='$COMMAND' -v count=${#VARIABLES[@]} -p count=${#PARAMS[@]}"
debug_msg "Source: FLAG from ${FCR_FLAG:+env}${FLAG_VALUE:+/cmd}, COMMAND from ${FCR_COMMAND:+env}${COMMAND:+/cmd}"

# Validate command if -e was provided
if [[ -n "$COMMAND" ]]; then
    if ! validate_command "$COMMAND"; then
        exit 1
    fi
fi

# Function to check if command is already running for current user
is_command_running() {
    local cmd="$1"
    shift
    local params=("$@")
    
    # If no command provided, nothing to check
    if [[ -z "$cmd" ]]; then
        debug_msg "No command provided for process check"
        return 1
    fi
    
    # Build what the full command line would look like in ps output
    local full_cmd="$cmd"
    
    # Add parameters if any (space-separated, as ps shows them)
    if [[ ${#params[@]} -gt 0 ]]; then
        for param in "${params[@]}"; do
            full_cmd="$full_cmd $param"
        done
    fi
    
    # Get the script name to exclude it from ps output
    local script_name=$(basename "$0")
    
    debug_msg "Checking if command is running: looking for EXACT match '$full_cmd', excluding script '$script_name'"
    
    # Check for running processes for current user
    if command -v ps >/dev/null 2>&1; then
        local current_user="${USER:-$(whoami)}"
        
        # Method 1: Use pgrep if available (most reliable, excludes self by default)
        if command -v pgrep >/dev/null 2>&1; then
            debug_msg "Using pgrep to check for command"
            # pgrep -f matches the full command line - use exact match with ^ anchor
            if pgrep -u "$current_user" -f "^$full_cmd\$" >/dev/null 2>&1; then
                debug_msg "Exact command found running via pgrep -f '^$full_cmd\$'"
                return 0
            fi
            
            # For safety, also check without $ anchor in case of trailing spaces
            if pgrep -u "$current_user" -f "^$full_cmd" >/dev/null 2>&1; then
                debug_msg "Command found running via pgrep -f '^$full_cmd'"
                return 0
            fi
        fi
        
        # Method 2: Try ps -f -u (Linux style)
        debug_msg "Trying ps -f -u method"
        if ps -f -u "$current_user" >/dev/null 2>&1; then
            # Escape regex special characters
            local grep_pattern=$(printf '%s' "$full_cmd" | sed 's/[][\.^$*+?{}|()]/\\&/g')
            
            # Use word boundaries for more exact matching
            if ps -f -u "$current_user" 2>/dev/null | grep -v grep | grep -v "$script_name" | grep -q "\b$grep_pattern\b"; then
                debug_msg "Exact command found running via ps -f -u | grep"
                return 0
            fi
        else
            # Method 3: Try ps -f and filter by user (BSD style)
            debug_msg "Trying ps -f | grep method (BSD style)"
            local grep_pattern=$(printf '%s' "$full_cmd" | sed 's/[][\.^$*+?{}|()]/\\&/g')
            
            if ps -f 2>/dev/null | grep -v grep | grep -v "$script_name" | grep "$current_user" | grep -q "\b$grep_pattern\b"; then
                debug_msg "Command found running via ps -f | grep user | grep"
                return 0
            fi
        fi
        
        # Method 4: Check /proc on Linux systems - EXACT MATCH ONLY
        if [[ -d "/proc" ]]; then
            debug_msg "Checking /proc for EXACT command match"
            for pid_dir in /proc/[0-9]*/; do
                if [[ -f "$pid_dir/cmdline" ]]; then
                    local pid=$(basename "$pid_dir")
                    # Get username for this PID
                    local proc_user=$(stat -c '%U' "$pid_dir" 2>/dev/null || ls -ld "$pid_dir" | awk '{print $3}')
                    
                    if [[ "$proc_user" == "$current_user" ]]; then
                        # Read command line (null-separated)
                        local proc_cmd=$(tr '\0' ' ' < "$pid_dir/cmdline" | sed 's/ $//')
                        
                        # Skip if it's our own script
                        if [[ "$proc_cmd" == *"$script_name"* ]]; then
                            continue
                        fi
                        
                        # Check for EXACT match only
                        if [[ "$proc_cmd" == "$full_cmd" ]]; then
                            debug_msg "Exact match found in /proc/$pid/cmdline: $proc_cmd"
                            return 0
                        fi
                    fi
                fi
            done
        fi
    fi
    
    debug_msg "Exact command not found running using any method"
    return 1
}

# Check if the command is already running (only if -e was provided)
if [[ -n "$COMMAND" ]] && is_command_running "$COMMAND" "${PARAMS[@]}"; then
    debug_msg "Command already running, exiting"
    echo "Command '$COMMAND' with specified parameters is already running for user ${USER:-$(whoami)}. Exiting." >&2
    exit 0
fi

# Build the output string
if [[ "$FLAG_VALUE" == "0" ]]; then
    # Shell mode: Normal shell command format
    OUTPUT="Exec exec"
    
    # Add environment variables if any
    if [[ ${#VARIABLES[@]} -gt 0 ]]; then
        OUTPUT="$OUTPUT env"
        for var in "${VARIABLES[@]}"; do
            var_quoted=$(printf '%q' "$var")
            OUTPUT="$OUTPUT $var_quoted"
        done
    fi
    
    # Add the command
    cmd_quoted=$(printf '%q' "$COMMAND")
    OUTPUT="$OUTPUT $cmd_quoted"
    
    # Add parameters
    for param in "${PARAMS[@]}"; do
        param_quoted=$(printf '%q' "$param")
        OUTPUT="$OUTPUT $param_quoted"
    done
    
    debug_msg "Shell mode output: $OUTPUT"
    
    # Output the final string
    echo "$OUTPUT"
    
else
    # FvwmCommand mode with custom flag string
    # Parse the -f string to handle cases like "AT tail fvwm-crystal.log"
    parse_f_string "$FLAG_VALUE"
    
    debug_msg "Parsed F-string: main parts=${FVWM_CMD_PARTS[*]}, remaining='$FVWM_CMD_REMAINING'"
    
    # Start building the inner string
    INNER_STRING=""
    
    # Add FvwmCommand parts (properly quoted)
    for part in "${FVWM_CMD_PARTS[@]}"; do
        # Quote part if it contains spaces or quotes
        if [[ "$part" =~ [[:space:]] ]] || [[ "$part" =~ [\"\'] ]]; then
            part_escaped=$(printf '%s' "$part" | sed 's/"/\\"/g')
            INNER_STRING="$INNER_STRING \"$part_escaped\""
        else
            INNER_STRING="$INNER_STRING $part"
        fi
    done
    
    # Add any remaining FvwmCommand arguments from the -f string
    if [[ -n "$FVWM_CMD_REMAINING" ]]; then
        # The remaining string should be added as-is (already formatted)
        INNER_STRING="$INNER_STRING $FVWM_CMD_REMAINING"
    fi
    
    # Add environment variables if any (and if command exists)
    if [[ ${#VARIABLES[@]} -gt 0 ]] && [[ -n "$COMMAND" ]]; then
        INNER_STRING="$INNER_STRING env"
        for var in "${VARIABLES[@]}"; do
            # For FvwmCommand, we need to handle quoting for variables with spaces
            if [[ "$var" =~ [[:space:]] ]] || [[ "$var" =~ [\"\'] ]]; then
                # Variable contains spaces or quotes, need to escape quotes
                var_escaped=$(printf '%s' "$var" | sed 's/"/\\"/g')
                INNER_STRING="$INNER_STRING \"$var_escaped\""
            else
                INNER_STRING="$INNER_STRING $var"
            fi
        done
    fi
    
    # Add the command if provided
    if [[ -n "$COMMAND" ]]; then
        # Quote command if it contains spaces
        if [[ "$COMMAND" =~ [[:space:]] ]] || [[ "$COMMAND" =~ [\"\'] ]]; then
            cmd_escaped=$(printf '%s' "$COMMAND" | sed 's/"/\\"/g')
            INNER_STRING="$INNER_STRING \"$cmd_escaped\""
        else
            INNER_STRING="$INNER_STRING $COMMAND"
        fi
    fi
    
    # Add parameters
    for param in "${PARAMS[@]}"; do
        # Quote parameter if it contains spaces
        if [[ "$param" =~ [[:space:]] ]] || [[ "$param" =~ [\"\'] ]]; then
            param_escaped=$(printf '%s' "$param" | sed 's/"/\\"/g')
            INNER_STRING="$INNER_STRING \"$param_escaped\""
        else
            INNER_STRING="$INNER_STRING $param"
        fi
    done
    
    # Trim leading space
    INNER_STRING="${INNER_STRING# }"
    
    # Create the final output: FvwmCommand "inner_string"
    OUTPUT="FvwmCommand $INNER_STRING"
    
    debug_msg "FvwmCommand mode output: $OUTPUT"
    debug_msg "Inner string for execution: $INNER_STRING"
    
    # Output the final string
    echo "$OUTPUT"
    
    # Execute via FvwmCommand WITH -c FLAG
    FVWM_CMD="$INNER_STRING"
    
    debug_msg "Executing via FvwmCommand: echo 'FvwmCommand "$FVWM_CMD"'
    
    # Actually execute with FvwmCommand "$FVWM_CMD"
    FvwmCommand "$FVWM_CMD" 2>/dev/null
    
    # Check if FvwmCommand succeeded
    if [[ $? -ne 0 ]]; then
        error_msg "Failed to execute FvwmCommand"
        exit 1
    fi
    
    debug_msg "FvwmCommand executed successfully"
fi