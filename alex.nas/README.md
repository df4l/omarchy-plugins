# NAS (alex.nas)

Widget de barre Omarchy : vérifie si le NAS répond (port NFS 2049), monte
l'export NFS sur `/mnt/nas`, l'ouvre dans le gestionnaire de fichiers par défaut (Folio), allume le NAS
en Wake-on-LAN et l'éteint par SSH.

- Installation système (une fois) : `~/.config/omarchy/plugins/alex.nas/bin/install`
  (nfs-utils, `/usr/local/bin/nas-nfs`, `/etc/sudoers.d/nas-nfs`)
- Clic gauche : popup · clic droit (si monté) : ouvrir dans Fichiers
- **Allumer** : paquet magique WoL vers l'adresse MAC configurée (port 9, broadcast)
- **Éteindre** (double clic pour confirmer) : démonte le partage puis
  `ssh <user>@<hôte> "sudo /sbin/shutdown now"`
- Molette en haut à droite du popup : adresse du NAS, export NFS, MAC, port
  WoL, intervalle, identifiants SSH (utilisateur, port, clé, mot de passe)
- Auth SSH recommandée : clé (`ssh-copy-id user@nas`). Le mot de passe, s'il
  est saisi, est stocké en clair dans `~/.config/omarchy/shell.json`.
