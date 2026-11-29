Runtime Cidre v1.5.24 (pile déjà compilée). Installation et mises à jour : par Verger, ou `sh installer_cidre.sh`.

Petite version de suivi de la 1.5.23, centrée sur Diablo IV. Rien ne change pour les autres jeux.

## Nouveautés

- **KosmicKrisp 0501, « relus légers »** (Diablo IV seulement, option de fiche `relus_legers = true`) : les nuanceurs
  relus du cache disque mais jamais lancés ne gardent plus leur AIR en mémoire. Il est relu du cache au premier
  lancement. D4 relit environ 46 000 nuanceurs et en lance environ 3 000 : 706 Mo d'AIR libérés par partie. Le gain
  en RAM réelle est plus faible, car ces données froides étaient déjà compressées par macOS. Validé avec le joueur
  le 28/11 : partie sans gel, 0 relecture ratée, relecture au plus 5,5 ms sur le fil du dessin.
  - Hors jeu, sur un rejeu de 40 000 nuanceurs : malloc de 1 446 à 796 Mo, temps total inchangé, et
    `vkGetPipelineCacheData` identique octet pour octet.
  - Si le cache disque a été évincé entre-temps, le nuanceur repasse par le MSL : une compilation, pas un plantage.
  - Pour couper : `CIDRE_RELUS_LEGERS=0`.
- **Battle.net : débogueur des processus 32 bits silencieux** (`CIDRE_BNET_DEBOGUEUR=silencieux|minidump|winedbg`).
  Le plantage de libcef 32 bits du client n'ouvre plus de fenêtre winedbg.
- **Catalogue des fiches** : une réponse coupée en plein envoi (AGW) est retentée au lieu de faire tomber la collecte.

## Points connus

- **Diablo IV et la mémoire** : le jeu prend 20 à 21 Go sur un Mac de 32 Go. Partir d'un Mac sans swap, avec Steam
  et Battle.net pour Mac fermés, reste conseillé.
- Le reste des points connus de la 1.5.23 vaut toujours.
