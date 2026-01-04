#!/bin/bash

set -euo pipefail

#----------------------------------------------
# variables
#----------------------------------------------

ENV_FILE="/path/to/.env/file"

#----------------------------------------------
# functions
#----------------------------------------------

die() {
  echo "$1"
  exit 1
}

load_env() {
  if [ -f $ENV_FILE ]; then
    source $ENV_FILE
  else
    die "ERROR: '${ENV_FILE}' not found. Exiting..."
  fi
}

check_repo_exits() {
  echo "Checking if $1 exists..."
  CHECK_STATUS=$(curl -s -o /dev/null -w "%{http_code}" \
      -H "Authorization: token $GITEA_TOKEN" \
      "$GITEA_URL/api/v1/repos/$GITEA_USERNAME/$1")

  if [ "$CHECK_STATUS" == "200" ]; then
    return 0 # True: exits
  else
    return 1 # False: does not exist
  fi
}

# to confirm with y/n
# $1 : confirm string
# return:
#   0 = true
#   1 = false
confirm() {
  while true; do
    echo ""
    echo "${1}"
    read -p "(y/n) > " confirm
    case $confirm in
      [yY]|[yY][eE][sS])
        return 0
        ;;
      [nN]|[nN][oO])
        return 1
        ;;
      *)
        echo "Invalid input. Please enter y or n."
        ;;
    esac
  done
}

# to make a new repo
# $1 : repo name
repo_new() {
  if [ ${1} == "empty" ]; then
    die "No repo given. Exiting..."
  fi

  if confirm "Are you sure you want to create a repo callen '${1}'?"; then
    echo "Creating repository '${1}' on Gitea..."
    load_env

    if check_repo_exits "${1}"; then
      die "Error: Repository '${1}' already exists on the server."
    fi

    # API call
    RESPONSE=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$GITEA_URL/api/v1/user/repos" \
          -H "Authorization: token $GITEA_TOKEN" \
          -H "Content-Type: application/json" \
          -d "{\"name\": \"$1\", \"private\": false}")

    # check result
    if [ "$RESPONSE" == "201" ]; then
      echo "Successfully created: $GITEA_URL/$GITEA_USERNAME/${1}"

      # initialize local git and add remote
      if confirm "Initialize current directory and add remote?"; then

        if [ ! -d ./.git ]; then
          echo "Not a git repo. Running 'git init'."
          git init
        else
          echo "Already a git repo."
        fi

        if git remote | grep -q "^origin$"; then
          echo "Existing 'origin' found. Removing it..."
          git remote remove origin
        fi

        git remote add origin "$GITEA_SSH_URL/$GITEA_USERNAME/${1}.git"
        echo "Local git initialized. Remote 'origin' added."

        if confirm "Would you like to make a initial commit and push?"; then
          git add .
          git commit -m "inital commit for gitea" --allow-empty
          git push -u origin main
        fi
        
      fi
    else
      die "Failed to create repo. Server returned HTTP: $RESPONSE"
    fi
  else
    die "You chose no. Exitting..."
  fi
}

# deleting a repo
# $1 : repo name
repo_delete() {
  if [ ${1} == "empty" ]; then
    die "No repo given. Exiting..."
  fi

  if confirm "Are you sure you want to remove the repo '${1}'?"; then
    load_env

    if ! check_repo_exits "$1"; then
      die "Repo '${1}' does not exits. Exiting..."
    fi

    DELETE_URL="$GITEA_URL/api/v1/repos/$GITEA_USERNAME/$1"

    RESPONSE=$(curl -s -o /dev/null -w "%{http_code}" -X DELETE "$DELETE_URL" \
        -H "Authorization: token $GITEA_TOKEN" \
        -H "Accept: application/json")

    # check response
    if [ "$RESPONSE" == "204" ]; then
        echo "Successfully deleted '${1}' from the server."
    elif [ "$RESPONSE" == "404" ]; then
        echo "Error: Repository '${1}' not found."
    else
        echo "Failed to delete. Server returned HTTP: $RESPONSE"
    fi
  else
    die "You chose no. Exitting..."
  fi
}

# showing all repos on server
# $1 : option (-h to show html link) (IF -r then more args)
# [$2] : repo name
# [$3] : -h for -r stack
repo_list() {
  load_env

  case "${1}" in

    -h|--http)
      echo "List of repositories for $GITEA_USERNAME (http format):"
      echo "-----------------------------------"
      curl -s -H "Authorization: token $GITEA_TOKEN" \
        "$GITEA_URL/api/v1/user/repos" | \
        jq -r '.[] | "\(.full_name) [\(if .private then "Private" else "Public" end)] - \(.html_url)"'
      ;;

    -r|--repo)
      shift
      # AFTER SHIFT
      # $1 : repo name
      # [$2] : for html link
      if [ ${1} == "empty" ]; then
        die "Expected a repo. Exiting..."
      else

        local API_URL="$GITEA_URL/api/v1/repos/$GITEA_USERNAME/${1}"
        
        case ${2} in

          -h|--http)
            curl -s -H "Authorization: token $GITEA_TOKEN" "$API_URL" | jq -r '.html_url'
            ;;

          *)
            curl -s -H "Authorization: token $GITEA_TOKEN" "$API_URL" | jq -r '.ssh_url'
            ;;

        esac
      fi
      ;;

    *)
      echo "List of repositories for $GITEA_USERNAME:"
      echo "-----------------------------------"
      curl -s -H "Authorization: token $GITEA_TOKEN" \
      "$GITEA_URL/api/v1/user/repos" | \
        jq -r '.[] | "\(.full_name): \(.ssh_url)"'
      ;;

  esac
}

print_help() {
  echo "Usage:"
  echo "gitea <option>"
  echo "  -c|--create <repo_name> : Create a new repo"
  echo "  -d|--delete <repo_name> : delete a existing repo"
  echo "  -h|--help : show usage"
  echo "  -l|--list [-h|--https] [-r|--repo <repo_name> [-h|--http]]: list all existing repos OR list specific repo"
  echo ""
}

#----------------------------------------------
# main script
#----------------------------------------------

if (( $# == 0 )); then
  die "No arguments were given. Use '-h' for help. Exiting..."
fi

case ${1} in

  -c|--create)
    shift
    repo_new "${1:-empty}"
    ;;

  -d|--delete)
    shift
    repo_delete "${1:-empty}"
    ;;

  -h|--help)
    print_help
    ;;
    
  -l|--list)
    shift
    repo_list "${1:-empty}" "${2:-empty}" "${3:-empty}"
    ;;

  *)
    die "not a valid usage."
    ;;

esac
