-- FiveM Project: Most Wanted board (Rank & File)
fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'fp_wanted'
author 'FiveM Project'
description 'Mission Row Most Wanted board: on-duty police post and remove wanted players, tiered bounties, NPC fugitives, tip-line hunts.'
version '1.0.0'

shared_scripts {
    '@ox_lib/init.lua',
    'config.lua',
}

client_scripts {
    'client/main.lua',
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/main.lua',
}

dependencies {
    '/onesync',      -- the server creates the wanted NPC peds itself
    'ox_lib',
    'ox_target',
    'oxmysql',
    'qbx_core',
    'ps-dispatch',   -- tip-line calls reach on-duty police like stolen-car calls
}
