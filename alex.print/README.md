# File d'impression (alex.print)

Widget de barre Omarchy, l'équivalent de l'icône imprimante de la barre des
tâches de Windows. L'icône n'apparaît que lorsqu'un document est dans la file
(avec leur nombre à partir de deux) et devient rouge si l'imprimante a un
problème : plus de papier, bourrage, hors ligne, suspendue…

- Clic gauche : la file, avec l'état, la taille et l'heure de chaque document
- Clic droit : réglages des imprimantes (`system-config-printer`)
- **Suspendre / Reprendre / Annuler** un document. Un document dont
  l'impression a commencé peut seulement être annulé.
- **Suspendre / Reprendre l'imprimante** : CUPS le réserve à l'administrateur,
  le mot de passe est donc demandé (polkit, via cups-pk-helper)
- **Tout annuler** : tous ses propres documents
- Notifications : impression terminée, échec, problème d'imprimante

`Service.qml` tourne une seule fois pour tous les écrans et lance
`bin/cups-queue watch`, abonné aux événements CUPS (diffusés sur D-Bus) : pas de
polling. L'abonnement est simplement renouvelé toutes les 5 minutes.

Dépendances : cups, python-pycups, python-dbus, python-gobject, cups-pk-helper,
system-config-printer.
