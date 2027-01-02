project('ferro-memories-linux', version: '0.2.0', meson_version: '>= 0.60')

install_data(
  'ferro_memories_gtk4.py',
  'ferro_memories_cli.py',
  'sqlite_brain_store.py',
  'inotify_watcher.py',
  'libsecret_store.py',
  'synapse_transports.py',
  'graph_3d_cairo.py',
  'tray_sni_dbus.py',
  'router_and_synapse.py',
  install_dir: get_option('bindir'),
  install_mode: 'rwxr-xr-x',
)

install_data(
  'README.md',
  install_dir: get_option('datadir') / 'doc' / 'ferro-memories',
)
