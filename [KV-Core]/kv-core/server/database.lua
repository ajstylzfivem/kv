CreateThread(function()
    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS `players` (
            `id` int(11) NOT NULL AUTO_INCREMENT,
            `citizenid` varchar(50) NOT NULL,
            `cid` int(11) DEFAULT NULL,
            `license` varchar(255) NOT NULL,
            `name` varchar(255) NOT NULL,
            `money` text NOT NULL,
            `charinfo` text DEFAULT NULL,
            `job` text NOT NULL,
            `gang` text DEFAULT NULL,
            `position` text NOT NULL,
            `metadata` text NOT NULL,
            `inventory` longtext DEFAULT NULL,
            `last_updated` timestamp NOT NULL DEFAULT current_timestamp() ON UPDATE current_timestamp(),
            PRIMARY KEY (`citizenid`),
            KEY `id` (`id`),
            KEY `license` (`license`),
            KEY `last_updated` (`last_updated`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
    ]])

    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS `bans` (
            `id` int(11) NOT NULL AUTO_INCREMENT,
            `name` varchar(100) DEFAULT NULL,
            `license` varchar(100) DEFAULT NULL,
            `discord` varchar(100) DEFAULT NULL,
            `ip` varchar(100) DEFAULT NULL,
            `reason` text DEFAULT NULL,
            `expire` int(11) DEFAULT NULL,
            `bannedby` varchar(255) NOT NULL DEFAULT 'KV',
            PRIMARY KEY (`id`),
            KEY `license` (`license`),
            KEY `discord` (`discord`),
            KEY `ip` (`ip`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
    ]])

    print('^2[kv-core]^7 database ready')
end)
