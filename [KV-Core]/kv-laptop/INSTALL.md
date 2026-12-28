# Install

Start order in server.cfg: oxmysql, your framework, your inventory, then kv-laptop.
Add two items, `laptop` and `gang_vpn`.

**ox_inventory** (QBox, or ESX/QBCore using it) - data/items.lua:

    ['laptop']   = { label = 'Laptop',   weight = 2000, stack = false },
    ['gang_vpn'] = { label = 'Gang VPN', weight = 100 },

**QBCore with qb-inventory** - qb-core/shared/items.lua:

    laptop   = { name = 'laptop',   label = 'Laptop',   weight = 2000, type = 'item', image = 'laptop.png',   unique = true,  useable = true, shouldClose = true },
    gang_vpn = { name = 'gang_vpn', label = 'Gang VPN', weight = 100,  type = 'item', image = 'gang_vpn.png', unique = false, useable = true, shouldClose = true },

**ESX without ox_inventory** - SQL:

    INSERT INTO items (name, label, weight) VALUES ('laptop', 'Laptop', 1), ('gang_vpn', 'Gang VPN', 1);

## Notes
- ESX has no gangs, so the laptop stores them. Make yourself boss from the laptop's Admin tab
  (needs `add_ace group.admin kvmdt.admin allow`). Other scripts: `exports['kv-laptop']:GetGang(source)`.
- ESX without ox_inventory: laptop items have no serial number.
- Selling scripts must still call `exports['kv-laptop']:DrugSale(source)` on the server.

## Dirty money
Set `Config.Upkeep.PayWith = 'dirty'`. `Config.Dirty.Type = 'auto'` picks:
kv-core `dirtymoney` account, ESX `black_money` account, QBox `black_money` item, QBCore `markedbills`.
If your server differs, set `Type` and `Name` in config.lua.
The gang bank holds clean cash only, so dirty money cannot be deposited and withdrawn as clean.
