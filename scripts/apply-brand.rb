# Installation metadata only. Does not create an account/user or touch provider credentials.
raise 'GV Connect branding expects Community edition' if ChatwootApp.enterprise?
settings = {
  'INSTALLATION_NAME' => 'GV Connect', 'BRAND_NAME' => 'GentleVanguard',
  'LOGO' => '/gv/logo.svg', 'LOGO_DARK' => '/gv/logo.svg', 'LOGO_THUMBNAIL' => '/gv/icon.svg',
  'ENABLE_ACCOUNT_SIGNUP' => false, 'CREATE_NEW_ACCOUNT_FROM_DASHBOARD' => false, 'DISPLAY_MANIFEST' => false
}
settings.each do |name, value|
  record = InstallationConfig.find_or_initialize_by(name: name)
  record.value = value
  record.save!
end
GlobalConfig.clear_cache
