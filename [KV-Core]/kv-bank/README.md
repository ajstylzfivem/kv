# kv-bank

UK style banking for the KV framework: bank branches and ATMs, walk up and press **E**.

## How it opens
Walk up to a branch (or an ATM prop). kv-notify shows the small **!**, press **E** for the prompt box ("Open bank" / "Use ATM"), then **Enter** to open the UI.

## Radial menu
With `kv-radial` running, an **ATM** option appears in the radial menu when you stand next to an ATM, and a **Bank** option when you are at a branch. It only shows when it applies. kv-radial is optional; the "!" + E prompt always works.

## Branch (full online banking)
- **Accounts:** balance, sort code and account number, debit card, cash in hand, 30 day money in / out, recent transactions.
- **Pay & transfer:** pay another player by sort code + account number. The name you type is checked against the account holder (like UK "Confirmation of Payee"), then a review screen, then confirm. Works for offline players too (the money is credited in the database).
- **Cash:** withdraw and deposit, quick amount chips.
- **Statements:** every transaction with money in / out and running balance, filters, search and paging. Salary and other bank changes made by other resources are logged too.
- **Paychecks:** wages are no longer paid in automatically. kv-core holds them until you collect them at a branch (not ATMs): pressing E shows a small box with two choices, **Open bank** and **Collect paycheck**. Use the Up / Down arrows to choose and Enter to confirm. Collecting puts the waiting pay into your account (it shows on your statement as Salary); with nothing waiting you get a notification instead.
- **Payees:** save, pay and remove payees.

## ATM
Found automatically by prop model (`Config.ATM.Models`). Withdraw, deposit and statements only, with a lower withdrawal limit (`Config.Limits.ATMWithdraw`).

## Install
1. Drop `kv-bank` into your resources folder.
2. `server.cfg`, after kv-core and kv-notify:
```
ensure kv-core
ensure kv-notify
ensure kv-bank
```
3. The tables (`kv_bank_transactions`, `kv_bank_payees`) are created automatically. Needs `oxmysql`.

## Config
`config.lua`: bank name, currency symbol, shared sort code, branch spots (use `/bankpos` to copy a new one), blips, ATM models, limits, quick amounts, payee limit.

## Notes
- Everything is checked on the server (amounts, balance, limits, session, distance to a branch, cooldown). The UI only asks.
- Accounts can not go overdrawn.
- Exports (client): `exports['kv-bank']:OpenBank()` and `exports['kv-bank']:OpenATM()`.
- Server event after every payment: `kv-bank:server:transfer (source, targetSourceOrNil, amount, reference)`.
- kv-core's own "+$ / -$" money notifications still appear alongside the bank's messages.
