---$$$$$$\ $$\     $$\ $$\   $$\  $$$$$$\   $$$$$$\  $$$$$$$\  $$$$$$\ $$$$$$$\ $$$$$$$$\  $$$$$$\  
--$$  __$$\\$$\   $$  |$$$\  $$ |$$  __$$\ $$  __$$\ $$  __$$\ \_$$  _|$$  __$$\\__$$  __|$$  __$$\ 
--$$ /  \__|\$$\ $$  / $$$$\ $$ |$$ /  \__|$$ /  \__|$$ |  $$ |  $$ |  $$ |  $$ |  $$ |   $$ /  \__|
--\$$$$$$\   \$$$$  /  $$ $$\$$ |\$$$$$$\  $$ |      $$$$$$$  |  $$ |  $$$$$$$  |  $$ |   \$$$$$$\  
---\____$$\   \$$  /   $$ \$$$$ | \____$$\ $$ |      $$  __$$<   $$ |  $$  ____/   $$ |    \____$$\ 
--$$\   $$ |   $$ |    $$ |\$$$ |$$\   $$ |$$ |  $$\ $$ |  $$ |  $$ |  $$ |        $$ |   $$\   $$ |
--\$$$$$$  |   $$ |    $$ | \$$ |\$$$$$$  |\$$$$$$  |$$ |  $$ |$$$$$$\ $$ |        $$ |   \$$$$$$  |
---\______/    \__|    \__|  \__| \______/  \______/ \__|  \__|\______|\__|        \__|    \______/ 
fx_version 'cerulean'
lua54 'yes'
game 'gta5'
version '1.0.8'
repository 'https://github.com/Framework-Forge/Syn_Sit'

dependencies {
	'pr_bridge',
}


shared_scripts {
	'@pr_bridge/init.lua',
	'shared/locale.lua',
	'shared/schema.lua',
	'shared/bootstrap.lua',
}
client_scripts{
	'client/client.lua',
	'client/utils.lua',
	
	'client/lean.lua',
	'client/sitanywhere.lua',
	'client/seating.lua',


	'client/runtime.lua',
	'client/editor.lua',

}
server_scripts {'server/main.lua','server/occupancy.lua','server/version.lua'}
files {
	'locales/*.lua',
	'data/seats.json',
	'data/settings.json',
}
escrow_ignore {
	'locales/*.lua',
	'shared/*.lua',
	'server/*.lua',
	'client/runtime.lua',
	'client/seating.lua',
	'client/editor.lua',
	'data/*.json',
	'client/client.lua',
	'client/utils.lua',
	'client/lean.lua',
	'client/sitanywhere.lua',
	'client/debug.lua',
	'config.lua',
	'customize_seats.lua',
	'polyseats.lua',
  }

