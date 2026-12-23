# omarchy-plugins

Mes plugins pour le shell [Omarchy](https://omarchy.org) (QML / Quickshell).

| Plugin | Type | Rôle |
|---|---|---|
| [`alex.accents`](alex.accents) | overlay | Chercher et taper les caractères spéciaux français (é, Ç, œ, «…), sur le modèle du sélecteur d'emojis. |
| [`alex.eject`](alex.eject) | widget de barre | Visible quand un disque externe est branché : monter, démonter, éjecter en toute sécurité (comme Windows). |
| [`alex.nas`](alex.nas) | widget de barre | État du NAS, montage NFS, allumage Wake-on-LAN, extinction par SSH. |
| [`alex.print`](alex.print) | widget de barre | Visible quand un document s'imprime : voir la file, suspendre, reprendre, annuler (comme Windows). |
| [`alex.vr-menu`](alex.vr-menu) | widget de barre | Visible quand SteamVR tourne : tuer SteamVR, enregistrer la vue VR (image + son). |
| [`alex.workspaces`](alex.workspaces) | widget de barre | Variante du widget `omarchy.workspaces` : numéros de workspaces avec les icônes des fenêtres, groupés par écran. |

## Installation

Copier (ou lier) le dossier du plugin dans `~/.config/omarchy/plugins/`, sous **son nom exact** (les scripts y sont appelés par ce chemin) :

```bash
ln -s "$PWD/alex.nas" ~/.config/omarchy/plugins/alex.nas
```

Puis l'ajouter à la barre depuis les réglages du shell.

### Étapes supplémentaires

- **alex.nas** : installation système une fois, `~/.config/omarchy/plugins/alex.nas/bin/install` (nfs-utils, helper de montage, règle sudoers). Régler l'adresse, l'export NFS et la MAC dans le popup (molette). Voir [son README](alex.nas/README.md).
- **alex.vr-menu** : pour que l'enregistrement choisisse tout seul la fenêtre « VR View », déclarer le picker dans `~/.config/hypr/xdph.conf` :

  ```
  screencopy {
      custom_picker_binary = /home/<vous>/.config/omarchy/plugins/alex.vr-menu/bin/vr-share-picker
  }
  ```

  Dans tous les autres cas, le picker habituel s'ouvre.
- **alex.accents** : l'overlay ne prend pas le focus clavier (l'application garde son curseur) : les touches lui arrivent par un sous-mode Hyprland nommé `accents`, que le plugin active à l'ouverture. À mettre dans `~/.config/hypr/bindings.lua` :

  ```lua
  o.bind("SUPER + CTRL + X", "Accents", "omarchy-shell shell toggle alex.accents")

  local function accents_key(name)
    return hl.dsp.exec_cmd("omarchy-shell -q alex.accents key " .. o.shell_quote(name))
  end

  hl.define_submap("accents", function()
    for letter in ("abcdefghijklmnopqrstuvwxyz"):gmatch(".") do
      hl.bind(letter, accents_key(letter))
      hl.bind("SHIFT + " .. letter, accents_key(letter:upper()))
    end
    for keysym, char in pairs({ eacute = "é", egrave = "è", ccedilla = "ç", agrave = "à", ugrave = "ù", SPACE = " " }) do
      hl.bind(keysym, accents_key(char))
    end
    for _, name in ipairs({ "BackSpace", "Left", "Right", "Up", "Down", "Prior", "Next" }) do
      hl.bind(name, accents_key(name), { repeating = true })
    end
    hl.bind("Return", accents_key("Return"))
    hl.bind("Escape", function()
      hl.dispatch(accents_key("Escape"))
      hl.dispatch(hl.dsp.submap("reset"))
    end)
    hl.bind("SUPER + CTRL + X", function()
      hl.dispatch(accents_key("Escape"))
      hl.dispatch(hl.dsp.submap("reset"))
    end)
  end)
  ```

## Licence

MIT
