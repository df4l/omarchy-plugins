# Éjecter (alex.eject)

Widget de barre Omarchy, l'équivalent de « Retirer le périphérique en toute
sécurité » de Windows. L'icône clé USB n'apparaît que lorsqu'un disque externe
(USB, carte SD, disque hot-plug) est branché.

- Clic gauche : panneau avec chaque disque et ses partitions
- Clic droit (un seul disque branché) : éjection directe
- **Éjecter** : démonte toutes les partitions du disque (et reverrouille les
  volumes LUKS ouverts), puis le met hors tension via udisks (`bin/eject`).
  Une notification dit quand le disque peut être débranché. Si un programme
  l'utilise encore, le panneau dit lequel.
- **Monter / Démonter / Ouvrir** par partition (`udisksctl`, sans sudo, dans
  `/run/media/$USER/<label>`). Un NTFS marqué « dirty » (débranché sans être
  éjecté) est monté en lecture seule, avec un message qui l'explique ; le
  réparer avec `sudo ntfsfix -d /dev/sdX1` (paquet ntfs-3g) ou `chkdsk` sous Windows
- Rafraîchi sur les événements udev et les changements de montages (pas de polling)

Dépendances : udisks2, util-linux, psmisc (`fuser`).
