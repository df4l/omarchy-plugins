# NAS (alex.nas)

Widget de barre Omarchy : vérifie si le NAS répond (port NFS 2049), monte
ses exports NFS chacun sur `/mnt/nas/<nom>`, les ouvre dans le gestionnaire de fichiers par défaut (Folio), allume le NAS
en Wake-on-LAN et l'éteint par SSH.

- Installation système (une fois) : `~/.config/omarchy/plugins/alex.nas/bin/install`
  (nfs-utils, `/usr/local/bin/nas-nfs`, `/etc/sudoers.d/nas-nfs`). À relancer
  quand `bin/nas-nfs` change (passage à plusieurs partages en 1.2.0)
- Clic gauche : popup · clic droit (si monté) : ouvrir le partage monté, ou
  `/mnt/nas` s'il y en a plusieurs
- **Partages** : une ligne par export avec Monter/Démonter et Ouvrir. Le nom
  du point de montage est le dernier dossier de l'export (`/mnt/Pool/Films` →
  `/mnt/nas/Films`, suffixé `-2` en cas de doublon)
- **Allumer** : paquet magique WoL vers l'adresse MAC configurée (port 9, broadcast)
- **Éteindre** (double clic pour confirmer) : démonte les partages puis
  `ssh <user>@<hôte> "sudo /sbin/shutdown now"`
- Molette en haut à droite du popup : adresse du NAS, liste des partages
  (**Ajouter**, **Détecter** liste les exports du NAS via `showmount -e`, ✕ pour
  retirer un partage non monté), MAC, port
  WoL, intervalle, identifiants SSH (utilisateur, port, clé, mot de passe)
- Auth SSH recommandée : clé (`ssh-copy-id user@nas`). Le mot de passe, s'il
  est saisi, est stocké en clair dans `~/.config/omarchy/shell.json`.
