#!/bin/sh

PROFILES_SETTINGS="x-apple.systempreferences:com.apple.Profiles-Settings.extension"
ACCOUNTS_SETTINGS="x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension"
PROFILE_IDENTIFIER="com.fastmail.iosprofile.b1f140b2"
DISK_IMAGE="~/Documents/Bootstrap/secrets.dmg"
PROFILE_FILE="/Volumes/Secrets/fastmail.mobileconfig"

# Assumes iCloud already setup, including access to iCloud Drive and Passwords

profile_installed() {
    profiles list 2> /dev/null | grep -qF "$PROFILE_IDENTIFIER"
}

# Homebrew

if [ ! -x /opt/homebrew/bin/brew ]; then
    /bin/bash -c \
	    "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
else
	echo "Homebrew already installed"
fi
eval "$(/opt/homebrew/bin/brew shellenv)"
brew update
brew upgrade --yes
brew install git

# Oh My Zsh!
if [ ! -e ".oh-my-zsh" ]; then
    sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" "" --unattended --keep-zshrc
else
    echo "Oh-My-Zsh! already installed"
fi

echo "CHECKING SOFTWAREUPDATE"
sudo softwareupdate -ia --verbose


# Setup gh credientials so we can get to private dotfiles repo
if ! command -v gh &> /dev/null; then
	echo "Installing the GitHub CLI..."
	brew install gh
else
	echo "All good"
fi


KEY="$HOME/.ssh/id_ed25519"

# 1. Log in only if not already authenticated
if ! gh auth status --hostname github.com >/dev/null 2>&1; then
  gh auth login --web --hostname github.com --git-protocol ssh --clipboard \
    --skip-ssh-key --scopes admin:public_key
fi

# 2. Generate a key only if one doesn't exist
if [ ! -f "$KEY" ]; then
  mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh"
  ssh-keygen -t ed25519 -C "$(whoami)@$(hostname)" -f "$KEY"
fi

# 3. Upload only if this key isn't already on the account
PUBKEY_BODY=$(awk '{print $2}' "$KEY.pub")
if ! gh api user/keys --jq '.[].key' | grep -qF "$PUBKEY_BODY"; then
  gh ssh-key add "$KEY.pub" --title "$(hostname)"
fi

# Fastmail setup

if profile_installed; then
    echo "The FastMail accounts profile is already installed, to remove:"
    echo "profiles remove -identifier $PROFILE_IDENTIFIER"
else
    mount_point=$(diskutil image attach --readOnly --plist "$DISK_IMAGE" \
        | plutil -convert json -o - - \
        | jq -r '."system-entities"[] | select(."mount-point") | ."mount-point"')

    if [ -n "$mount_point" ] && [ -d "$mount_point" ]; then
        open "$PROFILE_FILE"
        echo "Approve profile installation in settings"
        echo "Or press [enter] to skip"
        open "$PROFILES_SETTINGS"
        until profile_installed; do
            if read -r -t 5 _ < /dev/tty; then
                echo "Skipping, FastMail accounts won't be set up"
                break
            fi
        done
        diskutil eject "$mount_point"
    else
        echo "Couldn't mount $DISK_IMAGE, skipping FastMail accounts setup" >&2
    fi
fi

# macOS has no profile for Google accounts, and it signs in through the browser
sleep 10
echo "Add your Google account: click 'Add Account...', choose Google,"
echo "sign in through the browser and keep Mail enabled"
open "$ACCOUNTS_SETTINGS"
read -r -p "Press enter once it's added... " _ < /dev/tty

echo "SETTING UP CHEZMOI DOTFILES"

if ! command -v chezmoi >/dev/null 2>&1; then
    brew install chezmoi
else
    echo "Chezmoi is already installed"
fi

if [ ! -d "$HOME/.local/share/chezmoi/.git" ]; then
  GIT_SSH_COMMAND="ssh -o StrictHostKeyChecking=accept-new" \
    chezmoi init --apply git@github.com:ph37/dotfiles.git
fi

brew bundle install --file="$HOME/Brewfile"

echo "Setting up brew autoupdate to run every 12 hours"
if ! brew autoupdate status 2>&1 | grep -qi "installed and running"; then
  brew autoupdate start 12h --upgrade --cleanup --immediate --sudo
fi

# Disable click on desktop to show files
defaults write "com.apple.WindowManager" EnableStandardClickToShowDesktop --bool false


# Clone bootstrap repo
git clone git@github.com:ph37/bootstrap.git

if [ ! "$(xattr -p 'com.apple.fileprovider.pinned#PX' "$HOME/Documents")" = "1" ]; then 
   echo "Warning: Documents folder does not have keep downloaded flag set"
fi

