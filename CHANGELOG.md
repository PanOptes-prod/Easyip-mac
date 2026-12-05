# Historique des versions

## 1.2.0 — décembre 2026
- Retour du choix d'interface dans la barre d'outils : « automatique » (toutes les interfaces) ou une seule interface, LAN ou Wi-Fi. Le choix est mémorisé.
- Avec une interface choisie, la recherche et les changements d'IP passent uniquement par elle ; les autres sont grisées dans la barre d'état.
- Quand deux interfaces partagent le même réseau, l'avertissement renvoie vers ce menu.
- Avertissement si l'interface choisie n'est plus active (câble débranché, Wi-Fi coupé).

## 1.1.1 — décembre 2026
- Correction d'un plantage au démarrage ou pendant la recherche, selon la configuration réseau (Wi-Fi + Ethernet).
- Chaque caméra est comparée au réseau de l'interface qui la relie au Mac : on peut garder le Wi-Fi pour internet et l'Ethernet pour les caméras. Le choix d'interface dans la barre d'outils disparaît.
- Les paquets sont filtrés par interface d'arrivée : une caméra n'est plus attribuée à la mauvaise interface.
- Avertissement quand une interface a un masque 255.255.255.255 (envoi impossible), avec la marche à suivre.
- Avertissement quand deux interfaces partagent le même réseau (ex. Wi-Fi et Ethernet en 192.168.0.x).

## 1.1.0 — décembre 2026
- Nouvelle interface : tableau triable, fiche caméra, vérification des adresses en direct, étapes du changement d'IP, journal coloré.
- Logo et couleurs Pan-Optes, en mode clair et sombre.
- Avertissement quand l'interface choisie est en Wi-Fi.
- Nouvelle icône.
- DMG prêt à installer, app universelle (Intel + Apple Silicon).

## 1.0 — novembre 2026
- Première version : détection des caméras AW-HE / AW-UE hors sous-réseau, changement d'IP, rappel des 20 minutes, interface FR/EN.
