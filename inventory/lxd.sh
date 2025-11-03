#!/bin/bash
################################################################################
################################################################################
# Name: lxd.sh
# Usage: lxd.sh --list --host host -h
# Description: LXD Dynamic Inventory Script for Ansible
# Created: 2025-11-03
# Copyright 2025, Victor Mendonca - http://victormendonca.com
#                                 - https://github.com/victorbrca
# License: Released under the terms of the MIT License
################################################################################
################################################################################

#-------------------------------------------------------------------------------
# Sets variables
#-------------------------------------------------------------------------------

# Basic usage
usage="lxd.sh [--list] [--host host]"

# Sets the help menu
help="$usage

  [no arg],
      Same as '--list'

  --list,
      Output all hosts info

  --host [host],
      Output specific host info

  -h,
    This help menu
"

#-------------------------------------------------------------------------------
# Functions
#-------------------------------------------------------------------------------

# Function to generate the full inventory
generate_inventory() {
  # Get the raw JSON list of all LXD instances
  lxd_json_output=$(lxc list --format json)

  # Initialize the main inventory structure
  base_inventory='{
    "_meta": {
      "hostvars": {}
    },
    "all": {
      "hosts": []
    }
  }'

  inventory=$(echo "$lxd_json_output" | jq -r --argjson base "$base_inventory" '
    # Function to safely find the first global IPv4 address (still useful for information)
    def find_ip:
        (.state.network // {} |
        to_entries |
        .[].value.addresses[]? |
        select(.family == "inet" and .scope == "global") |
        .address) // "";

    reduce .[] as $instance ($base;
        # 1. Define variables from instance properties
        ($instance.name) as $name |
        ($instance | find_ip) as $ip |
        ($instance.type | sub("-"; "_"; "g") | sub(" "; "_"; "g")) as $type |
        ($instance.status | ascii_downcase) as $state |
        # Ensure image.os is a string, defaulting to "unknown"
        ($instance.config["image.os"] | ascii_downcase // "unknown" | sub("-"; "_"; "g") | sub(" "; "_"; "g")) as $os_type |

        # 2. Build host variables for _meta
        {
            "ansible_host": $name,
            "ansible_lxd_ip": ($ip // ""),
            "ansible_lxd_type": $type,
            "ansible_lxd_os": $os_type,
            "ansible_lxd_state": $state
        } as $hostvars |

        # 3. Add host to groups and meta
        .all.hosts += [$name] |
        ._meta.hostvars[$name] = $hostvars |

        # 4. Group by type (container/virtual-machine)
        (.[$type] // {hosts: []}) as $type_group |
        (.[$type] = $type_group | .[$type].hosts += [$name]) |

        # 5. Group by OS type (e.g., ubuntu, debian, unknown)
        (.[$os_type] // {hosts: []}) as $os_group |
        (.[$os_type] = $os_group | .[$os_type].hosts += [$name]) |

        # 6. Group by state (running, stopped, etc.)
        (.[$state] // {hosts: []}) as $state_group |
        (.[$state] = $state_group | .[$state].hosts += [$name])
    )
  ')

  echo "$inventory"
}

#-------------------------------------------------------------------------------
# Main
#-------------------------------------------------------------------------------

# Default to --list if no arguments are provided
if [ "$#" -eq 0 ] ; then
  generate_inventory
# 1 argument
elif [ "$#" -eq "1" ] ; then
  if [ "$1" == "-h" ]; then
    echo "$help"
  elif [ "$1" == "--list" ]; then
    generate_inventory
  else
    echo "Invalid option $1"
    echo "$help"
    exit 1
  fi
# 2 arguments
elif [ "$#" -eq "2" ] ; then
  if [ "$1" == "--host" ]; then
    # When using --host, return just the hostvars for that specific host.
    # We generate the full inventory and filter for simplicity.
    INVENTORY=$(generate_inventory)
    HOST_NAME="$2"

    # Extract host variables from _meta.hostvars
    HOST_VARS=$(echo "$INVENTORY" | jq -r "._meta.hostvars.\"$HOST_NAME\"")

    # Check if host variables were found
    if [ "$HOST_VARS" != "null" ]; then
        echo "$HOST_VARS"
    else
        echo "{}"
    fi

  else
    echo "Invalid option $1"
    echo "$help"
    exit 1
  fi
else
  echo "Too many options"
  echo "$help"
  exit 1
fi
