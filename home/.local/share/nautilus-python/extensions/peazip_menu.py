# PeaZip submenu in the Nautilus right-click menu (needs python3-nautilus).
import os
import subprocess

from gi.repository import GObject, Nautilus

PEAZIP = "peazip"  # ~/.local/bin/peazip (dark-mode wrapper) comes first on PATH
ACTIONS = [
    ("Add to archive...", "-add2archive"),
    ("Extract...", "-ext2main"),
    ("Extract here", "-ext2here"),
    ("Extract here (new folder)", "-ext2newfolder"),
    ("Test archive", "-ext2test"),
]


class PeaZipMenu(GObject.GObject, Nautilus.MenuProvider):
    def get_file_items(self, files):
        paths = [f.get_location().get_path() for f in files]
        paths = [p for p in paths if p]  # skip non-local (smb://, trash://, ...)
        if not paths:
            return []
        top = Nautilus.MenuItem(name="PeaZip::Top", label="PeaZip", icon="peazip")
        sub = Nautilus.Menu()
        top.set_submenu(sub)
        for i, (label, flag) in enumerate(ACTIONS):
            item = Nautilus.MenuItem(name=f"PeaZip::{i}", label=label)
            item.connect("activate", self._run, flag, paths)
            sub.append_item(item)
        return [top]

    def _run(self, _item, flag, paths):
        subprocess.Popen([PEAZIP, flag, *paths], start_new_session=True)
