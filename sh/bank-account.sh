#!/usr/bin/env sh
set -- _a8da71a "$@"; eval "shift; \${$1-false} || ! $1=true" && return # shpp:source_guard

if test "${BASH_VERSION+set}"; then eval 'cd "${BASH_SOURCE%[/\\]*}"' || cd .; elif test "${1-}" = _SCRDIR; then cd "$2" || exit; else cd "${0%[/\\]*}" || cd .; fi 2>/dev/null; set -- _SCRDIR ../.lib "$OLDPWD" "$@" # shpp:sources
. ../.lib/utils.sh
cd "$3" || exit; shift 3 # /shpp:sources

# A trial of an object with internal state and methods, written with mut_ functions.
# A bank account is held in one variable of the caller, $bank_account. The functions named mut_bank_account_* change it, and the other bank_account_* functions only read it. As the whole state is in one string, an account can be copied to another variable and brought back, which lets the caller keep more than one account.
# The fields are separated with US: the owner, the balance and the history, whose entries each end with RS.

readonly MSG_BANK_ACCOUNT_OWNER_NOT_GIVEN="the owner must be given"
readonly MSG_BANK_ACCOUNT_AMOUNT_NOT_GIVEN="the amount must be given"

# Split $bank_account into the caller's $bank_account_owner, $bank_account_balance and $bank_account_history.
mut_bank_account_fields_split_8dc67d8() {
  local s="${bank_account:?$MSG_MUT_VAR_EMPTY}"
  : "${bank_account_owner?$MSG_MUT_VAR_UNDECLARED}"
  : "${bank_account_balance?$MSG_MUT_VAR_UNDECLARED}"
  : "${bank_account_history?$MSG_MUT_VAR_UNDECLARED}"
  bank_account_owner="${s%%"$CH_US"*}"
  s="${s#*"$CH_US"}"
  bank_account_balance="${s%%"$CH_US"*}"
  bank_account_history="${s#*"$CH_US"}"
}

# Join the caller's $bank_account_owner, $bank_account_balance and $bank_account_history into $bank_account.
mut_bank_account_join_36eb07a() {
  : "${bank_account?$MSG_MUT_VAR_UNDECLARED}"
  bank_account="$bank_account_owner$CH_US$bank_account_balance$CH_US$bank_account_history"
}

# Test if the argument is an amount: a non-negative integer without a leading zero, which $((...)) would read as octal.
bank_account_amount_is_valid_bb08dd5() {
  case "$1" in
    (""|*[!0-9]*|0?*) return 1;;
  esac
}

# Open an account with the owner and the initial balance, 0 by default.
# Usage: mut_bank_account_new owner [balance]
mut_bank_account_new() {
  : "${bank_account?$MSG_MUT_VAR_UNDECLARED}"
  local bank_account_owner="${1:?$MSG_BANK_ACCOUNT_OWNER_NOT_GIVEN}"
  local bank_account_balance="${2:-0}"
  if ! bank_account_amount_is_valid_bb08dd5 "$bank_account_balance"
  then
    echo "invalid balance: $bank_account_balance" >&2
    return 1
  fi
  local bank_account_history="open $bank_account_balance$CH_RS"
  mut_bank_account_join_36eb07a
}

# Put the amount into the account.
# Usage: mut_bank_account_deposit amount
mut_bank_account_deposit() {
  local amount="${1:?$MSG_BANK_ACCOUNT_AMOUNT_NOT_GIVEN}"
  if ! bank_account_amount_is_valid_bb08dd5 "$amount" || test "$amount" -eq 0
  then
    echo "invalid amount: $amount" >&2
    return 1
  fi
  local bank_account_owner="" bank_account_balance="" bank_account_history=""
  mut_bank_account_fields_split_8dc67d8
  bank_account_balance=$((bank_account_balance+amount))
  bank_account_history="${bank_account_history}deposit $amount$CH_RS"
  mut_bank_account_join_36eb07a
}

# Take the amount out of the account. The account is left unchanged, and the exit status is 1, if the balance is not enough.
# Usage: mut_bank_account_withdraw amount
mut_bank_account_withdraw() {
  local amount="${1:?$MSG_BANK_ACCOUNT_AMOUNT_NOT_GIVEN}"
  if ! bank_account_amount_is_valid_bb08dd5 "$amount" || test "$amount" -eq 0
  then
    echo "invalid amount: $amount" >&2
    return 1
  fi
  local bank_account_owner="" bank_account_balance="" bank_account_history=""
  mut_bank_account_fields_split_8dc67d8
  if test "$amount" -gt "$bank_account_balance"
  then
    echo "insufficient balance: $bank_account_balance < $amount" >&2
    return 1
  fi
  bank_account_balance=$((bank_account_balance-amount))
  bank_account_history="${bank_account_history}withdraw $amount$CH_RS"
  mut_bank_account_join_36eb07a
}

# Get the owner of the account.
reply_bank_account_owner() {
  local bank_account_owner="" bank_account_balance="" bank_account_history=""
  mut_bank_account_fields_split_8dc67d8
  REPLY="$bank_account_owner"
}

# Get the balance of the account.
reply_bank_account_balance() {
  local bank_account_owner="" bank_account_balance="" bank_account_history=""
  mut_bank_account_fields_split_8dc67d8
  REPLY="$bank_account_balance"
}

# Print the history of the account, one entry on a line.
bank_account_history_print() {
  local bank_account_owner="" bank_account_balance="" bank_account_history=""
  mut_bank_account_fields_split_8dc67d8
  local entry
  while test -n "$bank_account_history"
  do
    entry="${bank_account_history%%"$CH_RS"*}"
    bank_account_history="${bank_account_history#*"$CH_RS"}"
    printf '  %s\n' "$entry"
  done
}

# Print the owner, the balance and the history of the account.
bank_account_print() {
  reply_bank_account_owner
  local owner="$REPLY"
  reply_bank_account_balance
  local balance="$REPLY"
  printf '%s: %s\n' "$owner" "$balance"
  bank_account_history_print
}

do_bank_account() {
  local bank_account=
  mut_bank_account_new "SMITH, John" 100
  mut_bank_account_deposit 50
  mut_bank_account_withdraw 30
  # The withdrawal is refused, and the account is left as it was.
  if ! mut_bank_account_withdraw 1000
  then
    echo "The withdrawal of 1000 was refused."
  fi
  bank_account_print

  # Keep more than one account by copying each to its own variable, and bring one back to $bank_account to work on it.
  local john="$bank_account"
  mut_bank_account_new "DOE, Jane"
  local jane="$bank_account"
  # Transfer 20 from John to Jane.
  local amount=20
  bank_account="$john"
  mut_bank_account_withdraw "$amount"
  john="$bank_account"
  bank_account="$jane"
  mut_bank_account_deposit "$amount"
  jane="$bank_account"

  echo

  bank_account="$john"
  bank_account_print
  bank_account="$jane"
  bank_account_print
}

if eval 'test "$0" = "${BASH_SOURCE-}"' || case "${0##*[/\\]}." in (bank-account.*) ;; (*) false;; esac # shpp:main_guard
then
  set -o nounset -o errexit
  do_bank_account "$@"
fi
