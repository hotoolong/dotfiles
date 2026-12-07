#!/bin/bash
# set +x

SCRIPT_DIR=$(cd $(dirname $0); pwd)
SETUP_FILES=`ls -1a | grep -E '^\.' | grep -v -E '^(\.|\.\.|\.git|\.gitignore|\.config|bin)$'`
# ~/.config/herdr にはソケットやセッションも置かれるため、ディレクトリごとではなくファイル単位でリンクする
CONFIGS=`ls -1a ${SCRIPT_DIR}/configs/. | grep -v -E '^(\.|\.\.|\.git|herdr)$'`
BINS=`ls -1a ${SCRIPT_DIR}/bin/. | grep -v -E '^(\.|\.\.|\.git)$'`

if [[ "$SHELL" != */fish ]]; then
    echo "Warning: Default shell is not fish (current: $SHELL)"
    echo "To make changes, execute the following command"
    echo "cat /etc/shells"
    echo "echo (which fish) | sudo tee -a /etc/shells"
    echo "chsh -s (which fish)"
fi

function create_symbolic_link() {
  if [ ! -e "$2" ]; then
    echo "create Symbolic link" "$2"
    ln -s "$1" "$2"
  else
    echo "skip Symbolic link" "$2"
  fi
}

function create_symbolic_links() {
  for file in ${SETUP_FILES[@]}
  do
    create_symbolic_link "${SCRIPT_DIR}/${file}" "${HOME}/${file}"
  done
}

function create_config_symbolic_links() {
  if [ ! -d "${HOME}/.config" ]; then
    mkdir "${HOME}/.config"
  fi

  for file in ${CONFIGS[@]}
  do
    create_symbolic_link "${SCRIPT_DIR}/configs/${file}" "${HOME}/.config/${file}"
  done
}

function create_herdr_symbolic_links() {
  mkdir -p "${HOME}/.config/herdr"
  create_symbolic_link "${SCRIPT_DIR}/configs/herdr/config.toml" "${HOME}/.config/herdr/config.toml"
}

function create_bin_symbolic_links() {
  if [ ! -d "${HOME}/bin" ]; then
    mkdir "${HOME}/bin"
  fi
  for file in ${BINS[@]}
  do
    create_symbolic_link "${SCRIPT_DIR}/bin/${file}" "${HOME}/bin/${file}"
  done
}

function setup_task_cli() {
  local repo_dir="${HOME}/ghq/github.com/hotoolong/t"
  if [ ! -d "$repo_dir" ]; then
    echo "clone hotoolong/t"
    # private リポジトリなので認証のない環境では失敗する。t が無くても他の setup は続けたい
    git clone ssh://git@github.com/hotoolong/t.git "$repo_dir" || {
      echo "skip t setup (clone failed)"
      return 0
    }
  fi
  create_symbolic_link "${repo_dir}/t" "${HOME}/bin/t"
}

function setup_claude_code() {
  if ! command -v claude &> /dev/null; then
    echo "skip Claude Code setup (claude command not found)"
    return 0
  fi

  local claude_dir="${SCRIPT_DIR}/configs/claude"

  echo "Setting up Claude Code..."

  # Register marketplaces
  if [ -f "${claude_dir}/marketplaces" ]; then
    while IFS= read -r marketplace || [ -n "$marketplace" ]; do
      [ -z "$marketplace" ] && continue
      if claude plugin marketplace list 2>/dev/null | grep -q "$marketplace"; then
        echo "skip marketplace: $marketplace (already registered)"
      else
        echo "add marketplace: $marketplace"
        claude plugin marketplace add "$marketplace"
      fi
    done < "${claude_dir}/marketplaces"
  fi

  # Install plugins
  if [ -f "${claude_dir}/plugins" ]; then
    while IFS= read -r plugin || [ -n "$plugin" ]; do
      [ -z "$plugin" ] && continue
      if claude plugin list 2>/dev/null | grep -q "$plugin"; then
        echo "skip plugin: $plugin (already installed)"
      else
        echo "install plugin: $plugin"
        claude plugin install "$plugin"
      fi
    done < "${claude_dir}/plugins"
  fi
}

function setup_herdr_plugins() {
  local herdr_bin
  herdr_bin=$(command -v herdr || "${HOME}/.local/bin/mise" which herdr 2>/dev/null)
  if [ -z "$herdr_bin" ]; then
    echo "skip herdr plugin setup (herdr command not found)"
    return 0
  fi

  local installed
  installed=$("$herdr_bin" plugin list 2>/dev/null)
  while IFS= read -r plugin || [ -n "$plugin" ]; do
    [ -z "$plugin" ] && continue
    if grep -qF "github:${plugin}@" <<< "$installed"; then
      echo "skip herdr plugin: $plugin (already installed)"
    else
      echo "install herdr plugin: $plugin"
      "$herdr_bin" plugin install -y "$plugin"
    fi
  done < "${SCRIPT_DIR}/configs/herdr/plugins"
}

function install_rust() {
  if command -v rustc &> /dev/null; then
    rustup update stable
    echo "Rust ($(rustc --version))"
  else
    echo "install Rust"
    curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
    source "$HOME/.cargo/env"
  fi
}

function install_mise() {
  local mise_bin="${HOME}/.local/bin/mise"

  if [ -x "$mise_bin" ]; then
    "$mise_bin" self-update --yes
  else
    echo "install mise"
    curl --proto '=https' --tlsv1.2 -sSf https://mise.run | sh
  fi
  echo "mise ($("$mise_bin" --version))"

  # mise はグローバル設定に加え、実行ディレクトリから / までの .tool-versions 等も読み、引数なし install はその全ツールを入れる。
  # / で実行するとさかのぼる先がなく、グローバル設定（dotfiles 管理分）だけが対象になる。$HOME だと ~/.tool-versions も入る
  "$mise_bin" install --cd /
}

function error() {
  echo 'error'
  exit 1
}

(
  create_symbolic_links &&
  create_config_symbolic_links &&
  create_herdr_symbolic_links &&
  create_bin_symbolic_links &&
  setup_task_cli &&
  install_rust &&
  install_mise &&
  setup_herdr_plugins &&
  setup_claude_code
) || error
