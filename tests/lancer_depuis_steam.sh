#!/bin/sh
# Faire fonctionner le bouton « Jouer » de Steam sur un jeu Windows.
#
# A poser dans les options de lancement du jeu, dans Steam :
#
#   /chemin/vers/cidre/tests/lancer_depuis_steam.sh %command%
#
# Steam remplace %command% par l'executable du jeu et ses arguments, et nous
# transmet son environnement : SteamAppId, SteamGameId, SteamOverlayGameId, et
# le chemin de son client. On ne simule rien et on ne contourne rien : on prend
# ce que Steam donne et on le presente a la pile, qui relaie vers le vrai
# client Steam de macOS par le pont lsteamclient.
#
# Le faux client n'est la que pour une chose : occuper ActiveProcess\pid dans le
# registre du prefixe, sans quoi SteamAPI_Init attend un client Windows qui
# n'existera jamais. C'est le vrai client natif qui repond derriere.
# Tout le corps est entre accolades, ferme par `exit` : le shell lit ainsi le
# fichier ENTIER avant d'executer quoi que ce soit, et n'y revient jamais. Sans
# cela, il lit au fil de l'execution : un fichier modifie pendant qu'un jeu
# tourne (mise a jour, edition) est repris a l'ancien decalage, au milieu d'une
# autre commande -- le 2026-10-13, `cidre play` a ainsi fini dans la
# desinstallation et efface le jeu. tests/tester_profils.sh verifie l'enveloppe.
{
set -e
R=$(cd "$(dirname "$0")" && cd .. && pwd)
# Descripteurs 3 a 9 de l'appelant fermes : sinon faux_steam, le wineserver et les
# services du prefixe les heritent et les gardent apres le jeu. `cidre` met son
# erreur en fd 3 : un `cidre play ... 2>&1 | tail` attendait la fin d'un tube
# qu'ils tenaient encore (2026-10-18, Demonologist ; cf. tests/fin_de_partie.sh).
exec 3>&- 4>&- 5>&- 6>&- 7>&- 8>&- 9>&-

# Hygiene avant lancement : un faux_steam ou un wineserver laisses par une
# session precedente font planter le nouveau lancement des le demarrage
# (access violation precoce, « ca se lance et ca se ferme »). Si AUCUN jeu ne
# tourne mais que des restes trainent, on les retire. On ne touche a rien si un
# jeu est deja en cours.
export WINEPREFIX=${WINEPREFIX:-$R/wine/pfx-arm64ec}
# Un jeu Battle.net (id bnet-<code>, `cidre play`) tourne dans le prefixe de
# Battle.net et part du client de Blizzard (tests/battlenet.sh) : pas de
# faux_steam, et le client deja ouvert n'est pas un reste. Il est ferme s'il
# l'a ete pour un autre jeu (il passe son environnement au jeu, et le prefixe se
# regle sans wineserver) ; un jeu Battle.net deja en cours : on ne part pas.
BNET=non; case ${CIDRE_JEU:-} in bnet-*) BNET=oui ;; esac
if [ $BNET = oui ]; then
   # (avec les arguments de `cidre play <id> -- ...` : $1 est l'executable)
   ( shift; sh "$R/tests/battlenet.sh" preparer "$CIDRE_JEU" "$@" ) && RCB=0 || RCB=$?
   [ $RCB -eq 0 ] || exit $RCB
elif ! pgrep -f '[v]ermintide2.exe' >/dev/null 2>&1; then
   pkill -9 -f '[c]:\\faux_steam.exe' 2>/dev/null || true
   # Le wineserver de CE prefixe, et lui seul : « wineserver -k » le retrouve
   # par le verrou du prefixe, lui demande de s'arreter (il emporte ses
   # processus) et ne le tue qu'au bout de 10 s. Pas de pkill sur la ligne de
   # commande : Wine lance son serveur par .../lib/wine/../../bin/wineserver,
   # que le motif 'wine11-arm64/bin/wineserver' n'a jamais attrape, et un motif
   # plus large tuerait aussi le serveur d'un autre prefixe.
   "$R/wine/wine11-arm64/bin/wineserver" -k 2>/dev/null || true
   sleep 1
fi

# Prefixe a jour du runtime : un runtime pose sans `cidre setup` (reconstruction
# de Wine sur la machine de dev) peut apporter une DLL que le prefixe n'a jamais
# inscrite -- winegstreamer le 2026-10-16 : toute video .mp4 de Media Foundation
# echouait et Sherlock Holmes Chapter One ne quittait plus son ecran de
# chargement. Rien a faire (quelques ms) tant que la liste des DLL n'a pas bouge.
sh "$R/tests/prefixe_a_jour.sh"

# Profil du jeu : options de lancement par appid, en donnees. Reglages generaux
# livres dans outil-steam/profils.toml ([defaut]), fiche du jeu dans la base de
# profils (profils/<appid>.toml, [cidre]), surcharges par l'utilisateur (ou
# Verger) dans ~/Library/Application Support/Cidre/profils.toml.
# cf. tests/profil_cidre.sh et profils/README.md.
# Un jeu hors Steam n'a pas d'appid : `cidre play` donne son id dans CIDRE_JEU.
JEU=${CIDRE_JEU:-${SteamAppId:-}}
PROFIL=$(sh "$R/tests/profil_cidre.sh" "$JEU" 2>/dev/null || true)
# Une option : l'environnement explicite garde la main (0/1 pour un booleen,
# la valeur telle quelle pour une option a choix, ex. CIDRE_D3D11=dxmt), sinon
# le profil.
profil() { printf '%s\n' "$PROFIL" | sed -n "s/^$1=//p" | head -1; }
opt() { # <cle du profil> <variable d'environnement>
   eval "v=\${$2:-}"
   case $v in 1) echo true; return ;; 0) echo false; return ;; '') ;; *) echo "$v"; return ;; esac
   profil "$1"
}
dxvk_config() { export DXVK_CONFIG="${DXVK_CONFIG:+$DXVK_CONFIG;}$1"; }
# kk_defaut <variable> <valeur> : option de KosmicKrisp posee a <valeur> si
# l'environnement ne la donne pas ; <valeur> 0, ou la variable a 0 dans
# l'environnement, la retire (plusieurs options ne regardent que sa presence).
# Les options posees sont dites au journal (KK_OPTIONS).
KK_OPTIONS=
kk_defaut() {
   eval "kk_v=\${$1:-}"
   [ -n "$kk_v" ] || kk_v=$2
   case $kk_v in
      0) unset "$1" ;;
      *) export "$1=$kk_v"; KK_OPTIONS="${KK_OPTIONS:+$KK_OPTIONS }${1#CIDRE_}=$kk_v" ;;
   esac
}

# Cache de pipelines Metal (KosmicKrisp) : les shaders compiles (MSL -> binaire
# Metal) sont ranges par jeu dans une archive MTL4 et relus au lancement suivant,
# pour ne compiler qu'une fois. Active par defaut des qu'on a un identifiant de
# jeu ; CIDRE_PIPELINE_CACHE=0 (ou cache_pipelines=0 dans le profil) le coupe.
if [ -n "$JEU" ] && [ "$(opt cache_pipelines CIDRE_PIPELINE_CACHE)" != false ]; then
   export MESA_KK_PIPELINE_CACHE="${MESA_KK_PIPELINE_CACHE:-${CIDRE_DIR:-$HOME/Library/Application Support/Cidre}/vkd3d-cache/$JEU}"
   # Pipelines precompiles livres par Cidre pour ce jeu, cette famille de GPU et
   # ce KosmicKrisp (tests/precompil_kk.sh, `cidre precompil`) : l'AIR et
   # l'archive de cette architecture, consultes avant toute compilation (0165).
   # Un MESA_KK_PRECOMPIL explicite garde la main.
   if [ -z "${MESA_KK_PRECOMPIL:-}" ]; then
      PRECOMPIL=$(sh "$R/tests/precompil_kk.sh" dossier "$JEU" 2>/dev/null || true)
      [ -z "$PRECOMPIL" ] || export MESA_KK_PRECOMPIL="$PRECOMPIL"
   fi
   # Reserve d'AIR de ce jeu, faite ici (0171) : chaque bibliotheque compilee y
   # est ecrite et relue aux lancements suivants, meme quand le cache de Metal
   # du processus wine l'a oubliee. Un dossier par cle de code de KosmicKrisp
   # (0208 : elle ne change que si le MSL produit change, pas a chaque mise a
   # jour du pilote) ; celles d'une autre cle ne serviraient plus a rien.
   # CIDRE_AIR_LOCAL=0 : pas de reserve.
   if [ -z "${MESA_KK_AIR_LOCAL:-}" ] && [ "${CIDRE_AIR_LOCAL:-1}" != 0 ]; then
      AIR_LOCAL=$(CIDRE_DIR="${CIDRE_DIR:-$HOME/Library/Application Support/Cidre}" sh "$R/tests/precompil_kk.sh" air_local "$JEU" 2>/dev/null || true)
      [ -z "$AIR_LOCAL" ] || export MESA_KK_AIR_LOCAL="$AIR_LOCAL"
   fi
fi

# Langue du jeu. langue = "auto" (defaut) : la langue de macOS, sinon l'anglais ;
# un code a deux lettres (ou CIDRE_LANGUE=fr) l'impose (tests/langue_cidre.sh).
# Un jeu choisit sa langue par l'une de trois voies :
#   - la locale Windows : Wine la tire de LC_ALL / LANG. On ne la laisse pas a
#     l'environnement -- Verger herite LANG=C.UTF-8 et Steam lance ses jeux sous
#     LC_ALL=en_US.UTF-8 : Wine annoncait en-US a tous les jeux (Sherlock Holmes
#     Chapter One en anglais). CIDRE_LOCALE la donne au seul Wine
#     (etape2_pile_arm64ec.sh) : ce script et ses outils restent en locale C
#     (sous fr_FR, le printf du shell refuse « 1.5 ») ;
#   - un fichier de reglages propre au jeu : table outil-steam/langues.conf,
#     ecrit plus bas, juste avant le lancement ;
#   - l'API Steam (GetCurrentGameLanguage) : le pont relaie la langue que le
#     client Steam donne au jeu, comme Steam sous Windows ; elle se change dans Steam.
# Le choix fait dans le jeu reste le sien : il l'enregistre dans ses reglages,
# qu'il relit avant la locale.
LANGUE=${CIDRE_LANGUE:-$(profil langue)}
case $LANGUE in fr|en|de|es|it|pt|ru|pl|ja|ko|zh) ;; *) LANGUE=auto ;; esac
LANGUES=$(sh "$R/tests/langue_cidre.sh" "$LANGUE" 2>/dev/null || true)
langue() { printf '%s\n' "$LANGUES" | sed -n "s/^$1=//p" | head -1; }
LANGUE_CODE=$(langue code)
[ -z "$(langue locale)" ] || export CIDRE_LOCALE="$(langue locale)"

# Ordonnancement memoire FEX. L'emulation TSO (defaut, pour la correction) taxe
# chaque acces memoire sensible a l'ordre : mesure sur micro-banc = jusqu'a 3,7x
# sur du code a fort trafic memoire. tso = false (ou CIDRE_TSO=0) la desactive
# -> gros gain CPU, au prix d'un risque de course sur du code lock-free qui
# compte sur l'ordre fort du x86. Opt-in, par jeu. Defaut : inchange.
case $(opt tso CIDRE_TSO) in
   false) export FEX_TSOENABLED=0 ;;
   true)  [ -n "${CIDRE_TSO:-}" ] && export FEX_TSOENABLED=1 ;;
esac
# TSO par module (FEX 0179), le TSO restant actif ailleurs :
#   tso_sans = "UnityPlayer.dll" (CIDRE_TSO_SANS) : modules exemptes, separes par
#     des espaces ; chacun est un nom de DLL/EXE (casse indifferente), ou la
#     syntaxe de FEX `module;debut-fin,...` pour n'en exempter que des plages
#     (decalages hexadecimaux depuis la base). Les acces que la metadonnee MSVC
#     du module dit volatils gardent le TSO. -> FEX_EXTENDEDVOLATILEMETADATA.
#   tso_msvc = true (CIDRE_TSO_MSVC=1) : la metadonnee volatile MSVC prise au mot
#     dans tous les modules qui en ont une (comme l'emulateur de Windows) : seuls
#     les acces listes gardent le TSO. -> FEX_VOLATILEMETADATAALLBLOCKS.
# Le code sans metadonnee (JIT Mono ou il2cpp, DLL d'avant VS 2019) garde le TSO.
TSO_SANS=${CIDRE_TSO_SANS:-$(profil tso_sans)}
TSO_SANS=$(printf '%s' "$TSO_SANS" | tr -d '"' | tr -s ' \t' '::' | sed 's/^://; s/:$//')
[ -n "$TSO_SANS" ] && [ -z "${FEX_EXTENDEDVOLATILEMETADATA:-}" ] && export FEX_EXTENDEDVOLATILEMETADATA="$TSO_SANS"
[ "$(opt tso_msvc CIDRE_TSO_MSVC)" = true ] && export FEX_VOLATILEMETADATAALLBLOCKS=1
# Extensions ARM de l'hote pour FEX (sous Wine/macOS il se croit sur un ARMv8.0
# nu) : posees ici pour que le journal les dise, etape2 les garde. Par defaut
# enablecrypto seul ; CIDRE_FEX_EXTENSIONS=1 ajoute celles de ce Mac qui
# gagnent aux bancs (aucun gain en jeu mesure, cf. tests/extensions_fex.sh).
export FEX_HOSTFEATURES=${FEX_HOSTFEATURES:-$(sh "$R/tests/extensions_fex.sh")}

# Synchro Wine en process (wine11 0103) : evenements, semaphores et mutex en
# memoire partagee, attente par os_sync_wait_on_address, sans aller-retour au
# wineserver (l'equivalent de fsync chez Proton). Lue par le wineserver a son
# demarrage : le serveur de ce prefixe vient d'etre arrete plus haut, le jeu en
# relance un qui la prend. -1,1 a -1,3 ms de CPU par image sur Expedition 33.
# sync_local = false (ou CIDRE_SYNC_LOCAL=0) revient au wineserver.
case $(opt sync_local CIDRE_SYNC_LOCAL) in
   false) export CIDRE_SYNC_LOCAL=0 ;;
   *)     export CIDRE_SYNC_LOCAL=1 ;;
esac

# Mode Deck simule (wine11 0160). Un jeu « Verifie Steam Deck » prend seul sa
# configuration Deck (definition, prereglages, upscaler) quand Steam lui dit qu'il
# tourne sur un Deck ; sur le Mac, le client repond non et le jeu se regle apres
# son banc automatique, souvent en Epique (Still Wakes the Deep : 20 fps contre 50
# en Moyen). deck = true (ou CIDRE_DECK=1) fait repondre oui par le pont Steam a
# IsSteamRunningOnSteamDeck, et a cette seule question. Le jeu peut alors aussi
# montrer les glyphes du Deck, viser 1280x800 ou plafonner ses images : essai,
# coupe par defaut. Cf. etude-proton.md (2026-10-16).
# Pas en D3D12 (dx12) quand l'option vient d'une fiche ou du profil : Expedition 33
# y tombait de 24,7 a 8,3 images/s (M1 Max, 2026-10-16), alors qu'en DXMT il gagne
# 28 %. CIDRE_DECK=1, explicite, garde la main (essais).
DECK_COUPE=
case $(opt deck CIDRE_DECK) in
   true)
      if [ -z "${CIDRE_DECK:-}" ] && [ "$(opt dx12 CIDRE_DX12)" = true ]; then
         DECK_COUPE=d3d12; unset CIDRE_DECK
      else
         export CIDRE_DECK=1
      fi ;;
   *)    unset CIDRE_DECK ;;
esac

# HUD fps/GPU a la demande : hud = true (ou CIDRE_HUD=1) -> compteur fps + charge
# GPU a l'ecran (pratique pour regler les options graphiques en voyant l'effet).
if [ "$(opt hud CIDRE_HUD)" = true ]; then
   [ -z "${DXVK_HUD:-}" ] && export DXVK_HUD=fps,gpuload,drawcalls,submissions,pipelines,frametimes
   export MTL_HUD_ENABLED=1   # HUD Metal d'Apple : GPU-ms reel par frame
fi

# Overlay Steam (Maj+Tab, amis, succes, notifications en jeu). Steam l'affiche
# dans un jeu Mac natif en injectant gameoverlayrenderer.dylib dans le processus ;
# il ne le fait pas pour nous (les variables DYLD_* ne survivent pas a /bin/sh).
# overlay = true (defaut ; CIDRE_OVERLAY=0 pour s'en passer) injecte la meme
# bibliotheque dans le Wine du jeu -- de lui seul, pas du faux client -- et fait
# presenter KosmicKrisp par le chemin Metal qu'elle sait accrocher (cf.
# etape2_pile_arm64ec.sh, NOTES §312). Sans effet pour un jeu hors Steam (pas
# d'appid : l'overlay n'aurait rien a quoi se rattacher) ou sans client Steam.
OVERLAY=
if [ "$(opt overlay CIDRE_OVERLAY)" = true ] && [ -n "${SteamAppId:-}" ]; then
   OVERLAY="$HOME/Library/Application Support/Steam/Steam.AppBundle/Steam/Contents/MacOS/gameoverlayrenderer.dylib"
   [ -f "$OVERLAY" ] || OVERLAY=
fi

# Presentation / vsync. En FIFO strict (vsync on), une frame qui rate le vblank
# 60 Hz fait chuter a 40/30 (pas 59) -- mesure DREDGE : 40 fps vsync on vs 69 off.
# vsync = false (ou CIDRE_VSYNC=0) force syncInterval=0 cote DXVK (pas de
# penalite vblank ; tearing possible). On l'ajoute au DXVK_CONFIG sans ecraser
# l'existant.
# KosmicKrisp (0258) garde la synchro d'affichage en IMMEDIATE (plus de
# dechirement en affichage direct, Demonologist M4) : vsync = false la lui fait
# couper aussi (CIDRE_WSI_VSYNC=0, debit libre, dechirement possible).
if [ "$(opt vsync CIDRE_VSYNC)" = false ]; then
   case ";${DXVK_CONFIG:-};" in
      *syncInterval*) : ;;
      *) dxvk_config "dxgi.syncInterval=0;d3d11.syncInterval=0" ;;
   esac
   export CIDRE_WSI_VSYNC=${CIDRE_WSI_VSYNC:-0}
fi

# DXVK async (build gplasync) : compile les pipelines en fond au lieu de bloquer
# le rendu -> tue le stutter de traversee. fils_compilation borne les fils
# compilateurs (0 = defaut DXVK, tous les coeurs).
[ "$(opt async CIDRE_ASYNC)" = true ] && export DXVK_ASYNC=1

# Renderer D3D12. Defaut : d3d12 builtin de Wine (etape2 : CIDRE_D3D12=b), qui
# retombe proprement en D3D11/DXVK si le jeu exige une interface D3D12 recente
# (cas PEAK : il exige le Feature Level 12.1, non supporte par KosmicKrisp -> DX11).
# dx12 = true (ou CIDRE_DX12=1) : installe vkd3d-proton arm64ec en system32 et
# force le natif (=n) pour du vrai D3D12 (FL 12.0). FL 12.1 (conservative raster,
# absente de Metal) reste hors de portee -- chantier KosmicKrisp.
if [ "$(opt dx12 CIDRE_DX12)" = true ]; then
   P12="$WINEPREFIX/drive_c/windows/system32"
   # CIDRE_VKD3D_DIR=<dossier> (essais) : un vkd3d-proton construit a part (ses
   # d3d12.dll et d3d12core.dll), pris avant celui du runtime pour ce lancement --
   # par exemple un build -Denable_profiling=true pour VKD3D_TIMESTAMP_PROFILE (temps
   # GPU par PSO). Le lancement suivant sans la variable remet celui du runtime.
   for d in d3d12core d3d12; do
      for cand in ${CIDRE_VKD3D_DIR:+"$CIDRE_VKD3D_DIR/$d.dll"} "$R/vkd3d/$d.dll" "$R/build/vkd3d-winarm64ec/libs/$d/$d.dll"; do
         [ -f "$cand" ] || continue
         cmp -s "$cand" "$P12/$d.dll" || cp "$cand" "$P12/$d.dll"
         break
      done
   done
   export CIDRE_D3D12=n
   # Annonce opt-in des capacites FL 12.x a KosmicKrisp (sparse/tiled tier 2, ROV,
   # conservative raster) pour que vkd3d-proton atteigne le Feature Level 12.1.
   # Best-effort : si le jeu cree vraiment une ressource tiled, ca peut echouer.
   # Sans custom_border en D3D12 : l'emulation des couleurs de bord ajoute a CHAQUE
   # lecture de texture une seconde lecture conditionnelle (banc : x1,5 sur un filtre
   # de 32 lectures ; Little Nightmares 12 -> 16 fps). vkd3d-proton s'en passe : les
   # bords standard restent exacts, un bord arbitraire devient noir transparent.
   export MESA_KK_EXPERIMENTAL="${MESA_KK_EXPERIMENTAL:-image_view_min_lod},fl12"
   # KosmicKrisp 0135 (min/max a zero signe teste en entier, exact) et 0136 (lecture
   # de texture d'un descripteur nul sans branche : Metal rend 0) : les branchements
   # par lecture empechent Metal de lancer les lectures en parallele. Banc : filtre de
   # 32 lectures 2,48 -> 0,78 ms. =0 retire la variable (le pilote ne regarde que sa
   # presence).
   case ${CIDRE_MINMAX_ZERO_ENTIER:-1} in
      0) unset CIDRE_MINMAX_ZERO_ENTIER ;;
      *) export CIDRE_MINMAX_ZERO_ENTIER=1 ;;
   esac
   case ${CIDRE_TEXTURES_NULLES_SANS_BRANCHE:-1} in
      0) unset CIDRE_TEXTURES_NULLES_SANS_BRANCHE ;;
      *) export CIDRE_TEXTURES_NULLES_SANS_BRANCHE=1 ;;
   esac
   # Shader Model 6.6 (Unreal 5 en D3D12, sm66 = true) : vkd3d-proton annonce SM 6.2+
   # malgre des denormaux fp32 non reglables (0142), KosmicKrisp les derivees dans les
   # nuanceurs de calcul (0143) et les atomiques 64 bits : min/max natifs de Metal sur
   # M2 et suivants (0144), emulees par verrous sur M1 (0153, exactes, 2,5 a 4,6 fois
   # le cout d'un max 32 bits). Sur M1, KosmicKrisp ferme aussi l'encodeur de calcul a
   # chaque barriere (0155) : sans cela, Lumen y rendait un bruit lumineux par blocs.
   if [ "$(opt sm66 CIDRE_SM66)" = true ]; then
      export CIDRE_VKD3D_DENORMAUX_LIBRES=1 CIDRE_DERIVEES_CALCUL=1 CIDRE_ATOMIQUES_64=1
      # Demi-precision native (KosmicKrisp 0261) : KK annonce les denormaux fp16
      # conserves (le materiel Apple les garde), vkd3d-proton expose alors
      # Native16BitShaderOpsSupported comme D3DMetal, et Unreal 5 prend ses
      # variantes FP16 (FidelityFX, TSR). Demonologist M4 : GPU -11 %, img/s
      # +10 %, image identique ; Elden Ring (sans SM 6.6) neutre. Pour toute fiche
      # sm66 ; demi_precision = false (ou CIDRE_DEMI_PRECISION=0) la retire.
      kk_defaut CIDRE_DEMI_PRECISION "$( [ "$(opt demi_precision CIDRE_DEMI_PRECISION)" = false ] && echo 0 || echo 1)"
   fi
fi

# Pile KosmicKrisp du 26/10 pour le vrai D3D12 (vkd3d-proton). Chaque option est
# coupee par defaut dans le pilote ; le lanceur les pose pour tout jeu en dx12,
# mesurees ensemble sur Demonologist (M4, UE 5.6) et ELDEN RING (M1) :
#   CIDRE_VISIB=2          barrieres sans l'option alias, sauf avant la copie des
#                          requetes d'occlusion (0250)               M4 +13 %
#   CIDRE_RESOLVE_GROUPE=4 resolutions d'horodatage groupees a la file et remises
#                          a zero differees (0251) : ~4 100 resolveCounterHeap/s
#                          a ~70-85 us de GPU chacune sous UE5      M4 +50 %
#   CIDRE_FILES=4          4 files Vulkan, vkd3d-proton ne serialise plus ses
#                          files D3D12 sur une seule file Metal (0252) M4 +11 %
#   CIDRE_AIR_DIRECT=1     NIR -> AIR sans le frontal MSL (0260), repli MSL par
#                          nuanceur : bibliotheque 0,36 s -> 2,5 ms ; ER M1 a
#                          froid 90 -> 31 s de chargement, mediane +6 %
#   CIDRE_TEX_COMPRESSION=3 compression sans perte gardee sur les textures a
#                          vues de meme disposition (0239), famille_gpu >= 9
#                          seulement : M4 +9-12 %, sans effet mesurable sur M1
# ELDEN RING M1 neutre ou mieux sur chacune, 0 erreur GPU. Les jeux D3D11/D3D9
# (DXVK, DXMT) n'en heritent pas : pas de mesure de non-regression sur eux.
# pile_kk = false (ou CIDRE_PILE_KK=0) n'en pose aucune ; CIDRE_<option>=0 en
# retire une, une valeur explicite garde la main.
if [ "$(opt dx12 CIDRE_DX12)" = true ] && [ "$(opt pile_kk CIDRE_PILE_KK)" != false ]; then
   kk_defaut CIDRE_VISIB 2
   kk_defaut CIDRE_RESOLVE_GROUPE 4
   kk_defaut CIDRE_FILES 4
   kk_defaut CIDRE_AIR_DIRECT 1
   FAMILLE_GPU=${FAMILLE_GPU:-$(sh "$R/tests/machine.sh" famille_gpu 2>/dev/null | sed -n 's/^famille_gpu=//p')}
   case $FAMILLE_GPU in
      ''|*[!0-9]*) kk_defaut CIDRE_TEX_COMPRESSION 0 ;;
      *) if [ "$FAMILLE_GPU" -ge 9 ]; then kk_defaut CIDRE_TEX_COMPRESSION 3
         else kk_defaut CIDRE_TEX_COMPRESSION 0; fi ;;
   esac
fi
# Options de KosmicKrisp propres a une fiche (mesurees jeu par jeu) :
#   calcul_avant_passe = true   calcul interne des dessins hisse avant la passe de
#                               rendu (0242) : ELDEN RING M1 mediane +18 %
#   compile_differee = true     compilation Metal sur une file de fils (0237)
#   code_kk = "nom ..."         options de generation de code (0156-0159, 0132,
#                               0256, 0263 : fusion_soumission, tess_phases,
#                               strip_sans_deroule ; 0271 : cbv_sans_bornes ; 0269 : min_lod_txf_libre ;
#                               0270 : sans_attachement_borne ; 0272 : horodatages_cpu ;
#                               0331 : fusion_effacements = CIDRE_FUSION_SOUMISSION=2 ;
#                               0340 : sans_tampon_vide ; 0350 : ecritures_groupees ; 0352-0356 :
#                               fences_utiles, atomiques_nulles_sans_branche, couches_sans_test,
#                               mul_sans_garde ; 0261 hors sm66 : demi_precision), noms en minuscules sans CIDRE_ : la plupart
#                               plantent ou ralentissent ailleurs (SSBO_SANS_BORNES
#                               seul : Unreal 5 faute au demarrage).
# Elles changent la cle du cache de pipelines. CIDRE_<option>=0 en retire une.
[ "$(opt calcul_avant_passe CIDRE_CALCUL_AVANT_PASSE)" = true ] && kk_defaut CIDRE_CALCUL_AVANT_PASSE 1
# compile_differee = <n> : n fils de compilation Metal (Diablo IV : 8) ; true = 1.
case $(opt compile_differee CIDRE_COMPILE_DIFFEREE) in
   true) kk_defaut CIDRE_COMPILE_DIFFEREE 1 ;;
   [1-9]|[1-9][0-9]) kk_defaut CIDRE_COMPILE_DIFFEREE "$(opt compile_differee CIDRE_COMPILE_DIFFEREE)" ;;
esac
for o in $(profil code_kk | tr -d '"'); do
   case $o in
      lectures_cachees|w10_sans_court_circuit|images_nulles_sans_branche|ssbo_sans_bornes|ssbo_nul_puits|contraction_malgre_precis|reductions_simd|minmax_zero_entier|textures_nulles_sans_branche|fusion_soumission|tess_phases|strip_sans_deroule|cbv_sans_bornes|min_lod_txf_libre|sans_attachement_borne|horodatages_cpu|sans_tampon_vide|fences_utiles|atomiques_nulles_sans_branche|couches_sans_test|mul_sans_garde|ecritures_groupees|demi_precision)
         kk_defaut "CIDRE_$(printf '%s' "$o" | tr '[:lower:]' '[:upper:]')" 1 ;;
      fusion_effacements) kk_defaut CIDRE_FUSION_SOUMISSION 2 ;;
      *) echo "code_kk : option inconnue ignoree : $o" >&2 ;;
   esac
done
# --- pile kk d4 : debut ---
# Pile de compilation des nuanceurs de Diablo IV (INTEGRATION_D4.md), coupee par defaut :
#   compilation_kk = "nom ..."  cache_disque (0430, CIDRE_CACHE_DISQUE=1 : cache Mesa sous le cache du jeu),
#                               frontal_differe (0431), sans_attente (0432, dessins sautes plutot qu'un gel),
#                               pipeline_paresseux (0433), fond (0441 : CIDRE_COMPILE_FOND=4 fils, liste chaude
#                               <cache>/liste-chaude-kk.bin), base_pipelines (0444 : <cache>/base-pipelines, pour le
#                               rejeu hors jeu), cache_fonctions (0451 : cache de fonctions Metal sans serialiseur),
#                               variantes (0471-0474 : <cache>/variantes-kk.bin, file kkvar).
#   Les variantes notees sont actives dans le pilote des qu'il a un cache de pipelines : le lanceur les coupe
#   (CIDRE_VARIANTES=0) pour un jeu qui ne les demande pas. CIDRE_<option>=0 en retire une, une valeur garde la main.
#   attente_present = "gpu"     (0470) vkWaitForPresentKHR rend a la fin du GPU, pas a l'affichage
#   cadence = <Hz>              (0461) chaque image affichee au moins 1/Hz s (CIDRE_WSI_CADENCE)
#   nan_strict = true           (0495) comparaisons NaN strictes de l'AIR direct (0440) et select des txf sur poignee
#                               nulle (0402), CIDRE_NAN_STRICT=1 : tuiles noires de Diablo IV ; ~4 % de GPU ailleurs
#   relus_legers = true         (0501) l'AIR des nuanceurs relus du cache disque et pas encore lances est libere, puis
#                               relu du cache au premier lancement (CIDRE_RELUS_LEGERS=1) : ~0,7 Go d'AIR froid sous D4
VARIANTES=non
for o in $(profil compilation_kk | tr -d '"'); do
   case $o in
      cache_disque|frontal_differe|pipeline_paresseux|cache_fonctions)
         kk_defaut "CIDRE_$(printf '%s' "$o" | tr '[:lower:]' '[:upper:]')" 1 ;;
      sans_attente) kk_defaut CIDRE_PIPELINE_SANS_ATTENTE 1 ;;
      fond) kk_defaut CIDRE_COMPILE_FOND 4 ;;
      base_pipelines) [ -z "${MESA_KK_PIPELINE_CACHE:-}" ] || kk_defaut CIDRE_BASE_PIPELINES "$MESA_KK_PIPELINE_CACHE/base-pipelines" ;;
      variantes) VARIANTES=oui ;;
      *) echo "compilation_kk : option inconnue ignoree : $o" >&2 ;;
   esac
done
[ -n "${CIDRE_BASE_PIPELINES:-}" ] && mkdir -p "$CIDRE_BASE_PIPELINES" 2>/dev/null
[ $VARIANTES = oui ] || [ -n "${CIDRE_VARIANTES:-}" ] || export CIDRE_VARIANTES=0
[ "${CIDRE_VARIANTES:-}" = 0 ] || KK_OPTIONS="${KK_OPTIONS:+$KK_OPTIONS }VARIANTES=${CIDRE_VARIANTES:-notees}"
[ "$(profil attente_present | tr -d '"')" = gpu ] && kk_defaut CIDRE_WSI_ATTENTE_PRESENT gpu
[ "$(profil nan_strict)" = true ] && kk_defaut CIDRE_NAN_STRICT 1
[ "$(profil relus_legers)" = true ] && kk_defaut CIDRE_RELUS_LEGERS 1
CADENCE=$(profil cadence)
case $CADENCE in ''|0|*[!0-9]*) : ;; *) kk_defaut CIDRE_WSI_CADENCE "$CADENCE" ;; esac
[ "${CIDRE_WSI_CADENCE:-}" != 0 ] || unset CIDRE_WSI_CADENCE
# --- pile kk d4 : fin ---

# Overrides DLL propres au jeu (base de compat, cf. profils.toml). Format Wine
# "a,b=n;c=b" (n=natif, b=builtin, =disable). etape2 les AJOUTE aux overrides par
# defaut (dxgi/d3d11/d3d12). De quoi forcer une audio, une d3dx ou une dll moteur
# par jeu, a la facon des recettes CrossOver, sans toucher au code.
DLLOV=${CIDRE_DLL_OVERRIDES:-$(profil dll_overrides)}
[ -n "$DLLOV" ] && export CIDRE_DLL_OVERRIDES="$DLLOV"

# Relachement cible des barrieres de cloture d'encodeur KosmicKrisp vers les
# vraies stages (au lieu de ALL->ALL) : laisse les passes GPU se recouvrir, gain
# en scene chargee (GPU-bound). Valide sur VT2. Un environnement explicite
# (y compris CIDRE_NARROW_BARRIERS=global pour le mode debug) garde la main.
# En vrai D3D12 (dx12), le mode « sur » (correctif 0125) : le relachement
# ignore l'etage VERTEX du cote consommateur, or vkd3d-proton le demande pour
# NON_PIXEL_SHADER_RESOURCE (lecture d'une cible rendue au sommet). Banc
# tests/bench_barriere_vertex.c, 2026-10-14 : mode cible 597 fautes sur 600
# quand la barriere demande VERTEX|FRAGMENT ou ALL_COMMANDS, mode « sur » 0 ;
# meme gain (-9 % de temps mur, bench_barriere_chaine.c) quand elle ne demande
# que FRAGMENT. Le mode cible reste celui de DXVK (VT2, valide en jeu).
if [ -z "${CIDRE_NARROW_BARRIERS:-}" ] && [ "$(profil narrow_barriers)" = true ]; then
   if [ "$(opt dx12 CIDRE_DX12)" = true ]; then
      export CIDRE_NARROW_BARRIERS=sur
   else
      export CIDRE_NARROW_BARRIERS=1
   fi
fi
# Garde d'index de KosmicKrisp (ses contournements 12 et 13) : faute de pouvoir
# se fier a Metal pour les lectures hors limites d'un tampon d'index, le pilote
# « deroule » chaque dessin indexe indirect par une passe de calcul -- ce qui
# coupe la passe de rendu en cours, a chaque dessin. Un moteur qui dessine tout
# en indirect (Unreal Engine 5) s'y effondre : Clair Obscur: Expedition 33
# passait de 0,6 a 15 images par seconde en la coupant. Sans elle, un dessin
# qui lirait au-dela de son tampon d'index n'a plus de filet : a n'oter que
# pour un jeu ou cela a ete essaye. Un environnement explicite garde la main.
if [ -z "${MESA_KK_DISABLE_WORKAROUNDS:-}" ] && [ "$(profil garde_index)" = false ]; then
   export MESA_KK_DISABLE_WORKAROUNDS=12,13
fi
# Pipelines Metal compiles hors du verrou du device (correctif 0130) : KosmicKrisp
# compile le pipeline Metal au premier dessin, et le faisait sous un verrou global ;
# les fils qui enregistrent en parallele (Job.Worker d'Unity en D3D12) s'y
# attendaient tous. PEAK en D3D12, meme parcours, 2026-10-14 : trous de plus de
# 250 ms 3,0 -> 0,9 par minute ; banc tests/bench_variantes_paralleles.c, 8 fils :
# 466 -> 102 ms, un fil neutre. Pour tous les jeux ; CIDRE_COMPILE_HORS_VERROU=0
# revient a l'ancien comportement (le pilote ne regarde que la presence de la
# variable : on la retire).
case ${CIDRE_COMPILE_HORS_VERROU:-1} in
   0) unset CIDRE_COMPILE_HORS_VERROU ;;
   *) export CIDRE_COMPILE_HORS_VERROU=1 ;;
esac
FILS=${CIDRE_FILS_COMPILATION:-$(profil fils_compilation)}
case $FILS in ''|0|*[!0-9]*) : ;; *) dxvk_config "dxvk.numCompilerThreads=$FILS" ;; esac

# LuaJIT veut la fenetre basse 64 bits (sinon plantage au boot, ex. Vermintide 2).
[ "$(opt luajit CIDRE_LUAJIT)" = true ] && export PROTON_OUVERT_LUAJIT=1

# Vrai plein ecran macOS (Space) automatique. winemac.drv promeut la fenetre de
# jeu qui couvre l'ecran vers un Space natif (equivalent Ctrl+Cmd+F) : couvre
# l'encoche du MacBook, laisse macOS scaler une resolution de jeu plus basse pour
# remplir l'ecran, et met l'app au premier plan en plein ecran -- condition du
# Game Mode. Generique tous jeux ; plein_ecran = false pour un jeu recalcitrant.
[ "$(opt plein_ecran CIDRE_PLEIN_ECRAN)" = true ] && export CIDRE_FULLSCREEN_SPACE=1

# Plein ecran exclusif sans changement de mode. Un jeu qui demande un mode
# d'ecran (ChangeDisplaySettings, DXGI SetFullscreenState) le voit applique,
# mais l'ecran reste a sa resolution : win32u emule le mode (EmulateModeset de
# Wine, pose ici par CIDRE_EMULATE_MODESET), la fenetre couvre l'ecran et
# l'image est mise a l'echelle et centree, comme en fenetre plein ecran. Le
# vrai changement de mode passait par le filtre de l'ecran (image floue) et
# par un mode sans Retina. Avec plein_ecran, le bureau presente au jeu est
# l'espace plein ecran lui-meme (sous la barre de menus d'un ecran a encoche).
# mode_emule = false rend l'ancien comportement a un jeu qui l'exigerait.
if [ -z "${CIDRE_EMULATE_MODESET:-}" ] && [ "$(opt mode_emule CIDRE_MODE_EMULE)" = true ]; then
   export CIDRE_EMULATE_MODESET=1
fi
# En mode emule, l'EDID vu par le jeu annonce la taille de l'espace (winemac,
# 0141) et non la definition native de la dalle : un jeu qui rend a la
# definition « native » du moniteur (Unreal) rendait sinon 4 fois plus de
# pixels qu'il n'en montre (Little Nightmares 12 -> 75 fps a 1728x1084).
# retina = true garde l'EDID de la dalle, pour qui veut ce rendu en 2x.
[ "$(opt retina CIDRE_RETINA)" = true ] && export CIDRE_RETINA=1

# Touches a leur place pour un clavier non QWERTY (winemac, 0151). Un jeu qui
# lit les codes virtuels (VK_W...) attend ses touches aux positions QWERTY ;
# Wine, comme Windows, les distribue selon les caracteres, et un joueur en
# AZERTY reassignait A/Q, Z/W, M... dans chaque jeu. clavier = "positions" :
# chaque touche de caracteres prend le code virtuel de sa position QWERTY (la
# touche Z de l'AZERTY est le W du jeu, la touche M son « ; », la touche 1 son
# 1). "systeme" (defaut) : le comportement de Wine. Le texte tape (discussion,
# noms) reste celui de la disposition macOS. Un jeu deja reassigne a la main
# est a remettre a ses touches par defaut. CIDRE_CLAVIER=positions pour un essai.
case $(opt clavier CIDRE_CLAVIER) in
   positions|true) export CIDRE_CLAVIER=positions ;;
   *)              unset CIDRE_CLAVIER ;;
esac

JOURNAL=${PROTON_OUVERT_JOURNAL:-$R/build/logs/steam-${JEU:-inconnu}.log}
mkdir -p "$(dirname "$JOURNAL")"
# Un journal detaille peut peser lourd : au-dela de 30 Mo, on repart d'un
# fichier neuf en gardant le precedent a cote.
if [ "$(stat -f %z "$JOURNAL" 2>/dev/null || echo 0)" -gt 30000000 ]; then mv -f "$JOURNAL" "$JOURNAL.precedent"; fi

[ $# -ge 1 ] || { echo "usage : a mettre dans les options de lancement Steam, suivi de %command%" >&2; exit 2; }

# Steam donne un chemin POSIX ; la pile veut un chemin vu de Windows. Tout ce
# qui est hors du disque C: du prefixe est accessible par Z:.
EXE=$1; shift
case $EXE in
   /*) DOSSIER=$(dirname "$EXE"); PROG=$(basename "$EXE") ;;
   *)  DOSSIER=$(pwd);            PROG=$EXE ;;
esac

DEBUT_EPOCH=$(date +%s)
# Preparation des shaders (tests/preparer_shaders.sh) : la taille de la liste
# chaude au lancement ; a la sortie, les pipelines lies pendant la partie sont
# notes faits pour ce KosmicKrisp, ce GPU et ce macOS (le jeu les a compiles).
PREP_DEBUT=
# Cache disque des nuanceurs de KosmicKrisp : 1 Gio par defaut, a la borne pour Diablo IV prepare (16/11 : chaque
# ecriture evincait un nuanceur prepare). Meme borne que `cidre play` (partir) et la preparation, pour un jeu lance
# depuis le client Steam.
[ -n "${MESA_SHADER_CACHE_MAX_SIZE:-}" ] || export MESA_SHADER_CACHE_MAX_SIZE=4G
[ -z "$JEU" ] || [ -z "${MESA_KK_PIPELINE_CACHE:-}" ] || PREP_DEBUT=$(sh "$R/tests/preparer_shaders.sh" debut "$JEU" 2>/dev/null)
{
   echo "=== $(date '+%F %T')  appid=${SteamAppId:-?}  jeu=$PROG"
   echo "    dossier : $DOSSIER"
   echo "    args    : $*"
   echo "    profil  : $(echo $PROFIL)"
   # Une fiche peut porter des variantes par machine (blocs [[machine]] de
   # profils/README.md, deja fondus dans le profil ci-dessus) : dire lesquelles jouent.
   VARIANTES=$(sh "$R/tests/fiche_profil.sh" variantes "$JEU" 2>/dev/null | tr '\n' ';' | sed 's/;$//; s/;/ ; /g')
   [ -z "$VARIANTES" ] || echo "    fiche   : variante pour cette machine (si $VARIANTES)"
   [ -z "${MESA_KK_PRECOMPIL:-}" ] || echo "    precompil : pipelines precompiles livres ($MESA_KK_PRECOMPIL)"
   [ -z "$KK_OPTIONS" ] || echo "    kk      : $KK_OPTIONS"
   [ -z "${MESA_KK_AIR_LOCAL:-}" ] || echo "    air local : $(ls "$MESA_KK_AIR_LOCAL/air" 2>/dev/null | grep -c '\.metallib$') bibliotheques en reserve ($MESA_KK_AIR_LOCAL)"
   [ -z "${CIDRE_DECK:-}" ] || echo "    deck    : mode Deck simule (IsSteamRunningOnSteamDeck rend vrai)"
   [ -z "$DECK_COUPE" ] || echo "    deck    : coupe en D3D12 (la fiche le demande ; CIDRE_DECK=1 pour forcer)"
} >>"$JOURNAL"

# Ce que Steam nous donne n'est pas forcement un binaire Windows : un jeu peut
# avoir une version macOS native, et l'option de lancement peut etre posee sur
# tous les jeux sans distinction. Si ce n'est pas un PE, on s'efface et on lance
# tel quel -- le script doit etre inoffensif la ou il n'a rien a faire.
if [ "$(head -c 2 "$DOSSIER/$PROG" 2>/dev/null)" != "MZ" ]; then
   echo "    pas un binaire Windows : lance tel quel, sans la pile" >>"$JOURNAL"
   cd "$DOSSIER"
   exec "./$PROG" "$@"
fi

# Version de Windows vue par le jeu : windows_version = "win7", "winxp"... quand
# il l'exige (CIDRE_WINDOWS_VERSION=win7 pour un essai) ; win10 sans l'option.
# Les jeux partagent le prefixe : elle est donc reglee a CHAQUE lancement, pour
# le jeu qu'on lance -- la valeur HKCU\Software\Wine\Version, que Wine lit avant
# la version du prefixe et que tous les processus du jeu voient (son lanceur,
# ce qu'il demarre). Sans l'option elle est retiree : un jeu ne laisse rien au
# suivant, et une version restee collee au prefixe (winecfg -v) est remise a
# Windows 10. Ecrit dans le registre sans demarrer Wine, donc ICI, avant le
# client de service : un wineserver en vie recrirait le registre a sa sortie.
# Une valeur inconnue est dite, et le jeu part en win10. Jamais bloquant.
# Cf. tests/version_windows.sh.
WINVER=${CIDRE_WINDOWS_VERSION:-$(profil windows_version)}
sh "$R/tests/version_windows.sh" poser "$WINVER" 2>&1 | tee -a "$JOURNAL" || true

# DLL prises dans system32 meme si le jeu en livre une copie : knowndlls =
# "d3d12 d3d12core" (Diablo II Resurrected, dont le dossier contient le D3D12
# de Microsoft pour Windows 7). Reglee a chaque lancement comme la version de
# Windows, dans HKLM\...\Session Manager\KnownDLLs, sans demarrer Wine ; un jeu
# sans l'option retire celles que Cidre avait posees pour un autre. Jamais
# bloquant. CIDRE_KNOWNDLLS pour un essai (=0 la coupe). Cf. tests/knowndlls.sh.
KDLL=$(opt knowndlls CIDRE_KNOWNDLLS)
[ "$KDLL" != false ] || KDLL=
sh "$R/tests/knowndlls.sh" poser "$KDLL" 2>&1 | tee -a "$JOURNAL" || true

# Rendu Direct3D 11 : d3d11 = "dxmt" (defaut depuis la 1.5.8) ou "dxvk" (CIDRE_D3D11=dxvk, repli).
# DXVK est un natif pose en system32 (dxgi,d3d11=n, cf. etape2). DXMT (D3D11 ->
# Metal en un saut, x3 a x4 mesure sur Expedition 33) est bati comme des
# builtins Wine : ses d3d11/dxgi/d3d10core/winemetal.dll vont dans
# lib/wine/aarch64-windows, son unixlib winemetal.so dans aarch64-unix, et ils
# se chargent avec =b -- ajoute apres le =n d'etape2, il gagne. Les builtins
# Wine d'origine sont sauvegardes avant d'etre remplaces, et remis des qu'un
# jeu se lance en dxvk : l'etat pose suit toujours l'option du jeu qu'on lance,
# meme quand deux jeux s'enchainent avec des options differentes. Les binaires
# viennent du runtime livre ($R/dxmt) ; sur la machine de dev, a defaut, de
# src/dxmt/build. Remplacement par mv, jamais cp par-dessus : ecraser une
# bibliotheque encore mappee par un jeu en cours tue ce jeu.
# Un jeu 32 bits (PE32 i386 : Dead Cells) ne charge rien de aarch64-windows : il
# lui faut la variante i386 de DXMT ($R/dxmt/i386, quatre DLL, la meme
# winemetal.so servant les deux largeurs par ses thunks wow64), posee dans
# lib/wine/i386-windows. Sans elle, le =b l'envoie sur le d3d11 builtin de Wine
# (wined3d), qui rend DXGI_ERROR_UNSUPPORTED a la creation du device -- le
# « DXError 887A0004 » du 2026-10-13 (tests/sonde_heaps.sh) ; un runtime sans
# DXMT i386 lance donc un jeu 32 bits en dxvk d'emblee.
# CIDRE_DXMT_DIR=<dossier> (essais) : un DXMT a la forme de $R/dxmt (cinq
# fichiers, plus i386/), pris avant le runtime livre pour ce lancement.
D3D11=$(opt d3d11 CIDRE_D3D11)
# metalfx : true ou un facteur de definition (voir plus bas), vide sinon
METALFX=$(opt metalfx CIDRE_METALFX)
case $METALFX in true|0.75|0.67|0.5) ;; *) METALFX= ;; esac
case $D3D11 in dxmt) ;; *) D3D11=dxvk ;; esac
# En vrai D3D12 (dx12), le DXGI est celui de DXVK, compagnon de vkd3d-proton
# (comme sous Proton) : celui de DXMT annonce 0 octet de memoire partagee, et
# Unity, qui voit un adaptateur « integre » en D3D12, refusait le D3D12 de PEAK
# (« Graphics Memory Less Than 3600 », manche du 2026-10-14 ; avec le DXGI de
# DXVK le filtre passe). Le D3D11 eventuel du jeu suit donc DXVK. Un
# CIDRE_D3D11=dxmt explicite garde la main (essais).
if [ "$D3D11" = dxmt ] && [ "$(opt dx12 CIDRE_DX12)" = true ] && [ -z "${CIDRE_D3D11:-}" ]; then
   D3D11=dxvk
   echo "    d3d11 : dxvk (dx12 : DXGI de DXVK pour vkd3d-proton)" >>"$JOURNAL"
fi
# Options DXMT propres au jeu (fiche ou profil : dxmt_config = "d3d11.cle=valeur;..."),
# placees devant DXMT_CONFIG de l'environnement, qui garde donc le dernier mot.
DXMTCFG=$(opt dxmt_config CIDRE_DXMT_CONFIG)
# async = true vaut aussi pour DXMT (d3d11.asyncPipelines) : un dessin dont le
# pipeline compile encore est saute au lieu de geler l'image (objet absent
# quelques images, premier lancement surtout). Une valeur dans dxmt_config ou
# DXMT_CONFIG garde la main.
if [ "$D3D11" = dxmt ] && [ "$(opt async CIDRE_ASYNC)" = true ]; then
   case ";$DXMTCFG;${DXMT_CONFIG:-};" in
      *asyncPipelines*) ;;
      *) DXMTCFG="d3d11.asyncPipelines=True${DXMTCFG:+;$DXMTCFG}" ;;
   esac
fi
# Carte annoncee (fiche : vk_identite = "1002:67df:AMD Radeon RX 580 Series", correctif KosmicKrisp
# 0167) : Vulkan (CIDRE_VK_IDENTITE) et DXGI (DXMT, ou DXVK pour dx12) annoncent la meme carte aux jeux
# qui avertissent devant une carte inconnue (Detroit: Become Human). Pour DXGI, seuls les identifiants
# (le nom de l'adaptateur reste celui de la machine). Un CIDRE_VK_IDENTITE explicite garde la main.
VKID=$(opt vk_identite CIDRE_VK_IDENTITE)
if [ -n "$VKID" ]; then
   export CIDRE_VK_IDENTITE="$VKID"
   VKVEN=${VKID%%:*}; VKDEV=${VKID#*:}; VKDEV=${VKDEV%%:*}
   case ";$DXMTCFG;${DXMT_CONFIG:-};" in
      *customVendorId*) ;;
      *) DXMTCFG="dxgi.customVendorId=$VKVEN;dxgi.customDeviceId=$VKDEV${DXMTCFG:+;$DXMTCFG}" ;;
   esac
   [ "$D3D11" = dxmt ] || dxvk_config "dxgi.customVendorId=$VKVEN;dxgi.customDeviceId=$VKDEV"
   echo "    carte annoncee : $VKID (Vulkan et DXGI)" >>"$JOURNAL"
fi
# Boite repondue OK sans s'afficher (fiche : boite_ok = "<extrait du texte>", correctif Wine 0221) :
# une boite OK ou OK/Annuler dont le texte contient l'extrait (casse ignoree) rend OK d'elle-meme.
# Detroit: Become Human demande a chaque lancement s'il faut continuer avec une carte graphique non
# reconnue. Un CIDRE_MSGBOX_OK explicite garde la main.
BOITE_OK=$(opt boite_ok CIDRE_MSGBOX_OK)
if [ -n "$BOITE_OK" ]; then
   export CIDRE_MSGBOX_OK="$BOITE_OK"
   echo "    boite OK d'office : texte contenant « $BOITE_OK »" >>"$JOURNAL"
fi
if [ "$D3D11" = dxmt ] && [ -n "$DXMTCFG" ]; then
   export DXMT_CONFIG="$DXMTCFG;${DXMT_CONFIG:-}"
   echo "    d3d11 : options DXMT du profil : $DXMTCFG" >>"$JOURNAL"
fi
WINDLL=$R/wine/wine11-arm64/lib/wine/aarch64-windows
WINUNIX=$R/wine/wine11-arm64/lib/wine/aarch64-unix
WINDLL32=$R/wine/wine11-arm64/lib/wine/i386-windows
SYS32=$WINEPREFIX/drive_c/windows/system32
SYSWOW=$WINEPREFIX/drive_c/windows/syswow64
BUILTINS_WINE=$R/wine/.wine-builtin-backup
DXMT_DLLS="d3d11 dxgi d3d10core"
# Un builtin Wine ne contient pas la chaine « dxmt » ; ceux de DXMT, si. (grep
# plutot que strings : sur un Mac sans outils de developpement, strings n'est
# qu'un relais qui propose de les installer.)
est_dxmt() { LC_ALL=C grep -q -a dxmt "$1" 2>/dev/null; }
poser() { # <source> <destination> : copie seulement si different, remplacement atomique
   cmp -s "$1" "$2" && return 0
   cp -p "$1" "$2.cidre-tmp" && mv -f "$2.cidre-tmp" "$2"
}
source_dxmt() { # <fichier> : le runtime livre d'abord, le build de dev a defaut
   case $1 in
      d3d10core.dll) dev=d3d10/$1 ;; winemetal.so) dev=winemetal/unix/$1 ;;
      winemetal.dll) dev=winemetal/$1 ;; *) dev=${1%.dll}/$1 ;;
   esac
   for cand in ${CIDRE_DXMT_DIR:+"$CIDRE_DXMT_DIR/$1"} "$R/dxmt/$1" "$R/src/dxmt/build/src/$dev"; do
      [ -f "$cand" ] && { echo "$cand"; return 0; }
   done
   return 1
}
source_dxmt32() { # <fichier> : la variante i386, memes sources
   case $1 in
      d3d10core.dll) dev=d3d10/$1 ;; winemetal.dll) dev=winemetal/$1 ;; *) dev=${1%.dll}/$1 ;;
   esac
   for cand in ${CIDRE_DXMT_DIR:+"$CIDRE_DXMT_DIR/i386/$1"} "$R/dxmt/i386/$1" "$R/src/dxmt/build-i386/src/$dev"; do
      [ -f "$cand" ] && { echo "$cand"; return 0; }
   done
   return 1
}
est_pe32() { # <exe> : champ Machine de l'en-tete PE = 0x014c (i386)
   pe=$(od -An -t u4 -j 60 -N 4 "$1" 2>/dev/null | tr -d ' ')
   case $pe in ''|*[!0-9]*) return 1 ;; esac
   [ "$(od -An -t x2 -j $((pe + 4)) -N 2 "$1" 2>/dev/null | tr -d ' ')" = 014c ]
}
retirer_dxmt32() { # <raison> : remet les builtins i386 de Wine si DXMT i386 est pose
   for d in $DXMT_DLLS; do
      [ -f "$WINDLL32/$d.dll" ] && est_dxmt "$WINDLL32/$d.dll" || continue
      if [ -f "$BUILTINS_WINE/i386/$d.dll" ]; then
         poser "$BUILTINS_WINE/i386/$d.dll" "$WINDLL32/$d.dll"
         echo "    d3d11 : $1 -> builtin Wine i386 $d.dll remis (DXMT etait pose)" >>"$JOURNAL"
      else
         echo "    d3d11 : $d.dll i386 est celui de DXMT et le builtin Wine n'a pas de sauvegarde : reinstaller le runtime (cidre setup)" >>"$JOURNAL"
      fi
   done
   rm -f "$WINDLL32/winemetal.dll" "$SYSWOW/winemetal.dll"
}
DXMT32=
if [ -d "$WINDLL32" ]; then
   DXMT32=1
   for f in d3d11.dll dxgi.dll d3d10core.dll winemetal.dll; do
      source_dxmt32 "$f" >/dev/null || { DXMT32=; break; }
   done
fi
if [ "$D3D11" = dxmt ] && [ -z "$DXMT32" ] && est_pe32 "$DOSSIER/$PROG"; then
   echo "    d3d11 : jeu 32 bits et pas de DXMT i386 dans ce runtime (ni $R/dxmt/i386 ni src/dxmt/build-i386) : on reste en dxvk" >>"$JOURNAL"
   D3D11=dxvk
fi
if [ "$D3D11" = dxmt ]; then
   for f in d3d11.dll dxgi.dll d3d10core.dll winemetal.dll winemetal.so; do
      source_dxmt "$f" >/dev/null || {
         echo "    d3d11 : dxmt demande mais $f introuvable (ni $R/dxmt ni src/dxmt/build) : on reste en dxvk" >>"$JOURNAL"
         D3D11=dxvk; break
      }
   done
fi
if [ "$D3D11" = dxmt ]; then
   for d in $DXMT_DLLS; do
      if [ -f "$WINDLL/$d.dll" ] && ! est_dxmt "$WINDLL/$d.dll"; then
         mkdir -p "$BUILTINS_WINE"
         cp -p "$WINDLL/$d.dll" "$BUILTINS_WINE/$d.dll"
      fi
      poser "$(source_dxmt $d.dll)" "$WINDLL/$d.dll"
   done
   poser "$(source_dxmt winemetal.dll)" "$WINDLL/winemetal.dll"
   poser "$(source_dxmt winemetal.so)"  "$WINUNIX/winemetal.so"
   # une copie en system32 pour que le chargeur resolve l'import de d3d11.dll
   [ -d "$SYS32" ] && poser "$(source_dxmt winemetal.dll)" "$SYS32/winemetal.dll"
   # la variante i386, pour un jeu (ou un lanceur de jeu) 32 bits : memes gestes,
   # builtins i386 de Wine gardes a part, winemetal.dll i386 aussi en syswow64
   if [ -n "$DXMT32" ]; then
      for d in $DXMT_DLLS; do
         if [ -f "$WINDLL32/$d.dll" ] && ! est_dxmt "$WINDLL32/$d.dll"; then
            mkdir -p "$BUILTINS_WINE/i386"
            cp -p "$WINDLL32/$d.dll" "$BUILTINS_WINE/i386/$d.dll"
         fi
         poser "$(source_dxmt32 $d.dll)" "$WINDLL32/$d.dll"
      done
      poser "$(source_dxmt32 winemetal.dll)" "$WINDLL32/winemetal.dll"
      [ -d "$SYSWOW" ] && poser "$(source_dxmt32 winemetal.dll)" "$SYSWOW/winemetal.dll"
   else
      # pas de variante i386 dans ce DXMT : celle d'un autre (essai, runtime
      # precedent) ne doit pas rester a cote d'une winemetal.so qui n'est pas la sienne
      retirer_dxmt32 "dxmt sans i386"
   fi
   DXMT_OV="dxgi,d3d11,d3d10core,winemetal=b"
   case ";${CIDRE_DLL_OVERRIDES:-};" in
      *";$DXMT_OV;"*) : ;;
      *) export CIDRE_DLL_OVERRIDES="${CIDRE_DLL_OVERRIDES:+$CIDRE_DLL_OVERRIDES;}$DXMT_OV" ;;
   esac
   echo "    d3d11 : dxmt pose depuis $(dirname "$(source_dxmt d3d11.dll)")${DXMT32:+, i386 compris} (builtins Wine gardes dans $BUILTINS_WINE)" >>"$JOURNAL"
   # L'overlay Steam (gameoverlayrenderer.dylib) figeait la presentation DXMT
   # (Expedition 33, 2026-10-11) : plus reproduit le 2026-10-17 (Sherlock, M1),
   # et ses couleurs sont justes avec 0174 (couche BGR10A2, CIDRE_OVERLAY_STEAM
   # pose par etape2). Il suit donc l'option overlay ; CIDRE_OVERLAY_DXMT=0 le
   # coupe pour un lancement.
   if [ -n "$OVERLAY" ] && [ "${CIDRE_OVERLAY_DXMT:-}" = 0 ]; then
      OVERLAY=
      echo "    d3d11 : dxmt -> overlay Steam coupe pour ce lancement (CIDRE_OVERLAY_DXMT=0)" >>"$JOURNAL"
   fi
   # metalfx = true : MetalFX spatial x2 sur la sortie (drawable aux pixels physiques
   # au lieu de l'agrandissement CoreAnimation). Sans bordure seulement : le plein
   # ecran exclusif change le mode d'affichage et donne un ecran noir.
   if [ -n "$METALFX" ]; then
      export DXMT_METALFX_SPATIAL_SWAPCHAIN=1
      echo "    d3d11 : dxmt -> MetalFX spatial x2 sur la sortie" >>"$JOURNAL"
   fi
   if [ "$(opt journal_detaille CIDRE_JOURNAL_DETAILLE)" = true ]; then
      export DXMT_LOG_LEVEL=${DXMT_LOG_LEVEL:-info} DXMT_LOG_PATH="${DXMT_LOG_PATH:-$(dirname "$JOURNAL")/dxmt}"
      mkdir -p "$DXMT_LOG_PATH"
   fi
else
   # dxvk : si DXMT est encore pose par un lancement precedent, on remet les
   # builtins Wine et on retire winemetal. Sinon rien a faire.
   for d in $DXMT_DLLS; do
      [ -f "$WINDLL/$d.dll" ] && est_dxmt "$WINDLL/$d.dll" || continue
      if [ -f "$BUILTINS_WINE/$d.dll" ]; then
         poser "$BUILTINS_WINE/$d.dll" "$WINDLL/$d.dll"
         echo "    d3d11 : dxvk -> builtin Wine $d.dll remis (DXMT etait pose)" >>"$JOURNAL"
      else
         echo "    d3d11 : $d.dll est celui de DXMT et le builtin Wine n'a pas de sauvegarde : reinstaller le runtime (cidre setup)" >>"$JOURNAL"
      fi
   done
   retirer_dxmt32 dxvk
   rm -f "$WINDLL/winemetal.dll" "$WINUNIX/winemetal.so" "$SYS32/winemetal.dll"
fi

# DLSS par MetalFX : dlss = "metalfx" (CIDRE_DLSS=metalfx), DXMT 64 bits seulement.
# Les extensions NVIDIA de DXMT (nvapi64.dll, nvngx.dll, $R/dxmt/nvext) font voir
# au jeu une carte NVIDIA (VendorId 10DE, nvapi « RTX ») et traduisent DLSS Super
# Resolution en MTLFXTemporalScaler, avec la profondeur, les vecteurs de mouvement
# et le jitter du jeu. Par fiche seulement : un jeu qui croit tourner sur NVIDIA
# peut prendre des chemins lents ailleurs (wiki DXMT « Vendor Extensions »).
# DXMT_ENABLE_NVEXT=1 fait ecrire a dxgi les cles NVIDIA du registre (NGXCore
# FullPath = system32) ; sans lui, dxgi les retire et nvapi/nvngx refusent de se
# charger. Le SDK NGX lie dans le jeu verifie la signature de nvngx.dll : on pose
# a sa place une copie du nvngx_dlss.dll signe du jeu (en system32 et a cote de
# l'executable), et =b fait charger le builtin de DXMT a sa place. Chaque fichier
# pose est note dans $NVEXT_POSES et retire au lancement suivant sans dlss.
DLSS=$(opt dlss CIDRE_DLSS)
case $DLSS in metalfx) ;; *) DLSS= ;; esac
# GARDE : DLSS -> MetalFX temporel bloque le GPU des Mac de famille Apple7 (M1) :
# quatre gels dans Expedition 33 (18, 19 et 20/10, dont deux paniques du noyau par le
# chien de garde de WindowServer), MetalFX dans le tampon du rendu comme dans une file
# a part ; le jeu meurt coince dans le pilote AGXG13X. Le M4 (Apple9) tient (46 images/s
# contre 40 en TSR, aucun gel). Decision du 2026-10-20 : DLSS seulement si famille_gpu
# >= 9, d'une fiche comme de l'environnement ; famille illisible = refus. Aucune cle de
# contournement (CIDRE_DLSS_ESSAI n'a plus d'effet). Apple8 (M2) n'est pas mesure.
# REPLI SPATIAL (0223) : sous la famille 9, dlss_repli = "spatial" (CIDRE_DLSS_REPLI=spatial)
# garde le DLSS du jeu mais le sert par MTLFXSpatialScaler (CIDRE_DXMT_DLSS_SPATIAL=1) :
# jamais de MetalFX temporel, qui y gele le GPU (cinquieme gel le 21/10, barrieres UAV
# gardees) ; le spatial y tourne deja a la presentation sans gel. Sans anticrenelage
# temporel : image moins lisse qu'en TSR. Sans dlss_repli, la garde refuse comme avant.
DLSS_SPATIAL=
if [ -n "$DLSS" ]; then
   FAMILLE_GPU=$(sh "$R/tests/machine.sh" famille_gpu 2>/dev/null | sed -n 's/^famille_gpu=//p')
   case $FAMILLE_GPU in ''|*[!0-9]*) FAMILLE_GPU= ;; esac
   if [ -z "$FAMILLE_GPU" ] || [ "$FAMILLE_GPU" -lt 9 ]; then
      if [ -n "$FAMILLE_GPU" ] && [ "$(opt dlss_repli CIDRE_DLSS_REPLI)" = spatial ]; then
         DLSS_SPATIAL=1
         echo "    dlss : metalfx en SPATIAL sur famille_gpu $FAMILLE_GPU (dlss_repli = spatial ; jamais de temporel sous 9)" >>"$JOURNAL"
      else
         echo "    dlss : metalfx refuse sur famille_gpu ${FAMILLE_GPU:-illisible} (il faut >= 9 : MetalFX temporel bloque le GPU du M1, Apple7 ; dlss_repli = \"spatial\" pour un DLSS sans temporel) : DLSS absent" >>"$JOURNAL"
         DLSS=
      fi
   fi
fi
unset CIDRE_DXMT_DLSS_SPATIAL
NVEXT_POSES=$R/wine/.cidre-nvext-poses
source_nvext() { # <fichier> : nvapi64.dll ou nvngx.dll
   case $1 in nvapi64.dll) dev=nvapi/$1 ;; *) dev=nvngx/$1 ;; esac
   for cand in ${CIDRE_DXMT_DIR:+"$CIDRE_DXMT_DIR/nvext/$1"} "$R/dxmt/nvext/$1" "$R/src/dxmt/build/src/$dev"; do
      [ -f "$cand" ] && { echo "$cand"; return 0; }
   done
   return 1
}
retirer_nvext() { # [raison] : sans raison, seulement les fichiers notes (avant une pose neuve)
   [ -f "$NVEXT_POSES" ] || return 0
   while IFS='	' read -r dest src; do
      [ -n "$dest" ] || continue
      if [ -f "$dest" ] && { [ ! -f "$src" ] || cmp -s "$dest" "$src"; }; then rm -f "$dest"; fi
   done <"$NVEXT_POSES"
   rm -f "$NVEXT_POSES"
   [ -n "$1" ] || return 0
   rm -f "$WINDLL/nvapi64.dll" "$WINDLL/nvngx.dll"
   echo "    dlss : $1 -> extensions NVIDIA retirees" >>"$JOURNAL"
}
poser_nvext() { # <source> <destination> : pose et note
   poser "$1" "$2" && printf '%s\t%s\n' "$2" "$1" >>"$NVEXT_POSES"
}
if [ -n "$DLSS" ] && [ "$D3D11" != dxmt ]; then
   echo "    dlss : metalfx demande mais le rendu est $D3D11 (DXMT seulement) : DLSS absent" >>"$JOURNAL"; DLSS=
fi
if [ -n "$DLSS" ] && est_pe32 "$DOSSIER/$PROG"; then
   echo "    dlss : jeu 32 bits, DXMT n'a pas d'extensions NVIDIA en i386 : DLSS absent" >>"$JOURNAL"; DLSS=
fi
if [ -n "$DLSS" ] && ! { source_nvext nvapi64.dll >/dev/null && source_nvext nvngx.dll >/dev/null; }; then
   echo "    dlss : metalfx demande mais nvapi64.dll/nvngx.dll introuvables (ni $R/dxmt/nvext ni src/dxmt/build) : DLSS absent" >>"$JOURNAL"; DLSS=
fi
if [ -n "$DLSS" ]; then
   retirer_nvext
   poser "$(source_nvext nvapi64.dll)" "$WINDLL/nvapi64.dll"
   poser "$(source_nvext nvngx.dll)" "$WINDLL/nvngx.dll"
   : >"$NVEXT_POSES"
   [ -d "$SYS32" ] && poser_nvext "$(source_nvext nvapi64.dll)" "$SYS32/nvapi64.dll"
   # le leurre signe : le nvngx_dlss.dll du jeu, sinon le nvngx de DXMT
   LEURRE=$(find "$DOSSIER" -maxdepth 8 -iname nvngx_dlss.dll -type f 2>/dev/null | head -1)
   if [ -n "$LEURRE" ]; then
      [ -d "$SYS32" ] && poser_nvext "$LEURRE" "$SYS32/nvngx.dll"
      # une ligne par dossier : les chemins de jeux ont des espaces (« SSK SSD »)
      { echo "$DOSSIER"; find "$DOSSIER" -maxdepth 4 -iname '*-Shipping.exe' -type f 2>/dev/null | while IFS= read -r e; do dirname "$e"; done; } \
         | sort -u | while IFS= read -r d; do
         # un nvngx.dll encore la apres retirer_nvext est celui du jeu : on n'y touche pas
         [ -e "$d/nvngx.dll" ] && continue
         poser_nvext "$LEURRE" "$d/nvngx.dll"
      done
      echo "    dlss : leurre signe ${LEURRE#$DOSSIER/} -> nvngx.dll (system32 et a cote de l'executable)" >>"$JOURNAL"
   else
      [ -d "$SYS32" ] && poser_nvext "$(source_nvext nvngx.dll)" "$SYS32/nvngx.dll"
      echo "    dlss : pas de nvngx_dlss.dll dans le jeu, nvngx.dll de DXMT en system32 (sans leurre signe)" >>"$JOURNAL"
   fi
   export DXMT_ENABLE_NVEXT=1
   # DLSS agrandit deja par MetalFX temporel : pas de second agrandissement
   # MetalFX (spatial x2 de DXMT) empile derriere lui
   if [ -n "${DXMT_METALFX_SPATIAL_SWAPCHAIN:-}" ]; then
      unset DXMT_METALFX_SPATIAL_SWAPCHAIN
      echo "    dlss : metalfx (spatial x2 de DXMT) ecarte, DLSS agrandit deja" >>"$JOURNAL"
   fi
   NVEXT_OV="nvapi64,nvngx=b"
   case ";${CIDRE_DLL_OVERRIDES:-};" in
      *";$NVEXT_OV;"*) : ;;
      *) export CIDRE_DLL_OVERRIDES="${CIDRE_DLL_OVERRIDES:+$CIDRE_DLL_OVERRIDES;}$NVEXT_OV" ;;
   esac
   if [ -n "$DLSS_SPATIAL" ]; then
      export CIDRE_DXMT_DLSS_SPATIAL=1
      echo "    dlss : metalfx -> DLSS Super Resolution par MTLFXSpatialScaler (CIDRE_DXMT_DLSS_SPATIAL=1, DXMT_ENABLE_NVEXT=1, nvapi64/nvngx depuis $(dirname "$(source_nvext nvngx.dll)"))" >>"$JOURNAL"
   else
      echo "    dlss : metalfx -> DLSS Super Resolution par MTLFXTemporalScaler (DXMT_ENABLE_NVEXT=1, nvapi64/nvngx depuis $(dirname "$(source_nvext nvngx.dll)"))" >>"$JOURNAL"
   fi
else
   if [ -f "$NVEXT_POSES" ] || [ -f "$WINDLL/nvngx.dll" ]; then retirer_nvext "sans dlss"; fi
fi
# generation_images (MTLFXFrameInterpolator de DXMT, CIDRE_DXMT_FG) : FERMEE partout,
# sans condition (decision du 2026-10-20) ; le M1 a panique le 18/10 en generation
# d'images. L'option d'une fiche ou de l'environnement est ignoree et notee ; un
# CIDRE_DXMT_FG herite est retire.
unset CIDRE_DXMT_FG
if [ "$(opt generation_images CIDRE_GENERATION_IMAGES)" = metalfx ]; then
   echo "    generation_images : metalfx refuse (fermee sur tous les Mac) : pas de generation d'images" >>"$JOURNAL"
fi

# metalfx en D3D12, Vulkan et DXVK (KosmicKrisp, 0202) : l'image du jeu est
# agrandie par MTLFXSpatialScaler jusqu'aux pixels physiques de la fenetre, a la
# place de l'etirement de CoreAnimation (x2 de la Retina, et mode emule quand le
# jeu rend sous la taille de l'espace). La definition du jeu reste la sienne :
# c'est elle qui fixe le gain. Un facteur (0.75, 0.67, 0.5) donne la definition
# visee, l'espace x facteur, a choisir dans le jeu ou a poser par sa fiche
# ([[reglages_jeu]]) ; elle est exportee dans CIDRE_METALFX_DEFINITION.
# KosmicKrisp ecrit « [CIDRE_METALFX] spatial AxB -> CxD » sur stderr a la
# creation de chaque swapchain.
if [ -n "$METALFX" ]; then
   export MESA_WSI_METAL_METALFX=1
   case $METALFX in
      0.75|0.67|0.5)
         set -- $(sh "$R/tests/machine.sh" ecran_largeur ecran_hauteur 2>/dev/null | sed 's/^[a-z_]*=//')
         if [ "${1:-0}" -gt 0 ] && [ "${2:-0}" -gt 0 ]; then
            export CIDRE_METALFX_DEFINITION="$(awk -v l="$1" -v h="$2" -v f="$METALFX" \
               'BEGIN { printf "%dx%d", int(l * f / 2 + 0.5) * 2, int(h * f / 2 + 0.5) * 2 }')"
         fi
         echo "    metalfx : spatial a la presentation (KosmicKrisp), facteur $METALFX : definition visee ${CIDRE_METALFX_DEFINITION:-inconnue} (espace ${1:-?}x${2:-?})" >>"$JOURNAL" ;;
      *) echo "    metalfx : spatial a la presentation (KosmicKrisp), definition du jeu" >>"$JOURNAL" ;;
   esac
fi

# --- d3d9 : debut ---
# Rendu Direct3D 9 : d3d9 = "dxvk" (DXVK -> Vulkan -> KosmicKrisp -> Metal) ou
# "wined3d" (le d3d9 builtin de Wine, sur l'OpenGL de macOS). Sans choix, un jeu
# 32 bits part en dxvk : son wined3d i386 passe par les relais wow64 d'opengl32,
# sur un OpenGL que macOS ne fait plus evoluer, quand l'i386 sur Vulkan tient
# depuis DREDGE (winevulkan rebase, §251). Un jeu 64 bits part en dxvk quand sa
# fiche dit D3D9 : `api = "d3d9"`, ou, sans `api`, d3d9 dans `api_disponibles`
# sans D3D10/11/12 ni Vulkan (Garry's Mod : "d3d9 opengl") ; les autres gardent
# wined3d (un jeu D3D11 qui charge d3d9.dll pour D3DPERF_*, comme Unreal, n'en
# change pas). Le d3d9
# de DXVK ne depend ni de son dxgi ni de son d3d11 : il cohabite avec DXMT. Sa
# variante i386 ($R/dxvk/i386, a defaut build/dxvk-win32) va en syswow64 ;
# l'arm64ec (x86_64 emule : $R/dxvk/async, puis stock, a defaut les builds
# dxvk-async-winarm64ec et dxvk-winarm64ec) en system32, pose ici a chaque
# lancement comme l'i386 -- `cidre setup` l'y met aussi, mais une remise a jour
# du prefixe par Wine y avait remis le builtin. =n les fait prendre au
# chargeur ; =b (wined3d) prend le builtin de Wine dans son propre dossier,
# meme avec celui de DXVK en place. CIDRE_DXVK32_DIR=<dossier>,
# CIDRE_DXVK64_DIR=<dossier> (essais) : un d3d9.dll pris avant celui du runtime.
est_dxvk() { LC_ALL=C grep -q -a -i dxvk "$1" 2>/dev/null; }
api_d3d9() { # oui si la fiche dit le jeu D3D9
   ad_a=$(profil api)
   if [ -n "$ad_a" ]; then [ "$ad_a" = d3d9 ] && echo oui; return 0; fi
   case " $(profil api_disponibles) " in
      *" d3d10"*|*" d3d11 "*|*" d3d12 "*|*" vulkan "*) ;;
      *" d3d9 "*) echo oui ;;
   esac
}
D3D9=$(opt d3d9 CIDRE_D3D9)
case $D3D9 in
   dxvk|wined3d) ;;
   *) if est_pe32 "$DOSSIER/$PROG" || [ "$(api_d3d9)" = oui ]; then D3D9=dxvk; else D3D9=wined3d; fi ;;
esac
if [ "$D3D9" = dxvk ]; then
   if est_pe32 "$DOSSIER/$PROG"; then
      D9=
      for cand in ${CIDRE_DXVK32_DIR:+"$CIDRE_DXVK32_DIR/d3d9.dll"} "$R/dxvk/i386/d3d9.dll" "$R/build/dxvk-win32/src/d3d9/d3d9.dll"; do
         [ -f "$cand" ] && { D9=$cand; break; }
      done
      if [ -z "$D9" ] || [ ! -d "$SYSWOW" ]; then
         echo "    d3d9  : dxvk demande mais pas de d3d9.dll i386 de DXVK (ni $R/dxvk/i386 ni build/dxvk-win32) : wined3d" >>"$JOURNAL"
         D3D9=wined3d
      else
         poser "$D9" "$SYSWOW/d3d9.dll"
         echo "    d3d9  : dxvk i386 pose depuis $(dirname "$D9")" >>"$JOURNAL"
      fi
   else
      D9=
      for cand in ${CIDRE_DXVK64_DIR:+"$CIDRE_DXVK64_DIR/d3d9.dll"} "$R/dxvk/async/d3d9.dll" "$R/dxvk/stock/d3d9.dll" \
                  "$R/build/dxvk-async-winarm64ec/src/d3d9/d3d9.dll" "$R/build/dxvk-winarm64ec/src/d3d9/d3d9.dll"; do
         [ -f "$cand" ] && est_dxvk "$cand" && { D9=$cand; break; }
      done
      if [ -n "$D9" ] && [ -d "$SYS32" ]; then
         poser "$D9" "$SYS32/d3d9.dll"
         echo "    d3d9  : dxvk arm64ec pose depuis $(dirname "$D9")" >>"$JOURNAL"
      elif est_dxvk "$SYS32/d3d9.dll"; then
         echo "    d3d9  : dxvk (arm64ec, system32)" >>"$JOURNAL"
      else
         echo "    d3d9  : dxvk demande mais pas de d3d9.dll arm64ec de DXVK (ni $R/dxvk/async ni build/dxvk-async-winarm64ec) : wined3d" >>"$JOURNAL"
         D3D9=wined3d
      fi
   fi
fi
[ "$D3D9" = dxvk ] && D3D9_OV="d3d9=n" || D3D9_OV="d3d9=b"
case ";${CIDRE_DLL_OVERRIDES:-};" in
   *";d3d9="*) : ;;
   *) export CIDRE_DLL_OVERRIDES="${CIDRE_DLL_OVERRIDES:+$CIDRE_DLL_OVERRIDES;}$D3D9_OV" ;;
esac
# --- d3d9 : fin ---

# Journal detaille : par defaut on fait taire Wine (WINEDEBUG=-all), ce qui rend
# muet aussi un Wine qui ne demarre pas. journal_detaille = true lui laisse ses
# messages d'erreur, pour le client de service comme pour le jeu.
JOURNAL_WINE=-all
if [ "$(opt journal_detaille CIDRE_JOURNAL_DETAILLE)" = true ]; then
   JOURNAL_WINE=err+all,fixme-all
   # Pour le jeu, les exceptions en plus (+seh) : la premiere dit pourquoi il
   # tombe, quand la derniere ligne d'erreur n'en montre que la consequence.
   # `cidre log` n'en rend que le debut.
   [ -n "${WINEDEBUG:-}" ] || export WINEDEBUG=$JOURNAL_WINE,+seh
   echo "    journal detaille : WINEDEBUG=$WINEDEBUG" >>"$JOURNAL"
fi

# Le client Steam de macOS : c'est lui qui repond derriere le pont, et rien ne
# dit qu'il tourne quand le jeu est lance par `cidre play` (Verger) plutot que
# par le bouton de Steam. Ferme, un jeu protege par le DRM de Steam demande
# steam://run/<appid> et sort aussitot (Expedition 33 : code 53, sans une ligne
# au journal). On l'ouvre donc (en arriere-plan, sans fenetre) et on attend
# qu'il soit connecte ; deja ouvert, on masque sa fenetre et on dit s'il mange
# le processeur -- jamais on ne le quitte. Ce qu'on a fait va au journal et a la
# sortie (le journal de lancement de Verger). Jamais bloquant : sans client, le
# jeu est lance quand meme, la trace dit pourquoi il tombera.
# CIDRE_SANS_STEAM=1 : on ne touche pas au client. Cf.
# tests/client_steam_natif.sh.
# Sans CIDRE_SEANCE, c'est le bouton de Steam qui nous lance : le client est en
# plein lancement, sa mesure d'avant ne vaut rien (celle de la partie suit).
if [ -n "${SteamAppId:-}" ] && [ "${CIDRE_SANS_STEAM:-}" != 1 ]; then
   PAR_LE_CLIENT=; [ "${CIDRE_SEANCE:-}" = 1 ] || PAR_LE_CLIENT=1
   CIDRE_STEAM_PAR_LE_CLIENT=$PAR_LE_CLIENT sh "$R/tests/client_steam_natif.sh" assurer 2>&1 | tee -a "$JOURNAL" || true
elif [ "${CIDRE_SANS_STEAM:-}" != 1 ]; then
   # Jeu hors Steam : le client ne lui sert a rien, mais s'il tourne et mange
   # le processeur, il le prend au jeu aussi.
   sh "$R/tests/client_steam_natif.sh" cpu 2>/dev/null | sed -n '2s/^/    /p' | tee -a "$JOURNAL" || true
fi

# Le client de service : un seul a la fois, reutilise s'il tourne deja.
# CIDRE_SANS_FAUX_STEAM=1 : pas de client de service (jeu Battle.net).
if [ "${CIDRE_SANS_FAUX_STEAM:-}" != 1 ] && ! pgrep -f 'c:\\faux_steam.exe' >/dev/null 2>&1; then
   WINEDEBUG=$JOURNAL_WINE CIDRE_OVERLAY_DYLIB= sh "$R/tests/etape2_pile_arm64ec.sh" 'c:\faux_steam.exe' >>"$JOURNAL" 2>&1 &
   # On attend SA ligne « inscrit » : celle d'un lancement precedent est deja
   # dans le journal, on ne compte que ce qui s'y ajoute.
   # (`|| true` : grep rend 1 quand il compte zero, et ce script est en `set -e`)
   inscrits() { grep -c "inscrit" "$JOURNAL" 2>/dev/null || true; }
   avant=$(inscrits); avant=${avant:-0}
   i=0
   while [ $i -lt 60 ]; do
      n=$(inscrits); [ "${n:-0}" -gt "$avant" ] && break
      sleep 1; i=$((i + 1))
   done
   # Sans lui, le jeu ne trouvera pas Steam ; et s'il n'a pas demarre, le jeu ne
   # demarrera sans doute pas non plus. Le dire, plutot que se taire.
   [ $i -lt 60 ] || echo "    client de service : pas demarre apres 60 s -- Wine ne repond pas ? (\`cidre doctor\` le dira)" >>"$JOURNAL"
fi

# Certains jeux font lancer par Steam un « lanceur » que la pile ne sait pas
# faire tourner -- un binaire .NET, par exemple. outil-steam/jeux.conf note
# alors l'executable que ce lanceur aurait demarre. Une ligne de donnees, pas
# une exception dans le code.
TABLE=$R/outil-steam/jeux.conf
if [ -n "${SteamAppId:-}" ] && [ -f "$TABLE" ]; then
   CIBLE=$(awk -v a="$SteamAppId" '$1==a {print $2; exit}' "$TABLE")
   if [ -n "$CIBLE" ]; then
      RACINE=$DOSSIER
      # Le chemin de la table est relatif au dossier du jeu, pas a celui de
      # l'executable que Steam a nomme : on remonte jusqu'a le trouver.
      while [ ! -f "$RACINE/$CIBLE" ] && [ "$RACINE" != "/" ]; do RACINE=$(dirname "$RACINE"); done
      if [ -f "$RACINE/$CIBLE" ]; then
         echo "    table  : $PROG remplace par $CIBLE" >>"$JOURNAL"
         # Le repertoire courant reste la RACINE du jeu, pas celui de
         # l'executable : c'est la que vivent ses donnees. Le lancer depuis
         # binaries/ faisait echouer Vermintide 2 avant meme qu'il ouvre son
         # journal -- symptome trompeur, puisqu'il plante de toute facon plus
         # loin (§284).
         DOSSIER=$RACINE; PROG=$CIBLE
         set --
         unset CIDRE_DOSSIER_TRAVAIL
      else
         echo "    table  : $CIBLE introuvable, on garde $PROG" >>"$JOURNAL"
      fi
   fi
fi

# Hors ligne sans anti-triche : la fiche nomme l'executable du jeu a lancer a la
# place de celui que Steam donne (ex. ELDEN RING : eldenring.exe au lieu de
# start_protected_game.exe, qui charge EasyAntiCheat et plante sous Cidre). Il
# est cherche dans le dossier de l'executable de Steam ; aucun fichier du jeu
# n'est renomme ni touche (une verification des fichiers par Steam ne casse
# rien). Les arguments de Steam sont gardes. CIDRE_EXE_SANS_ANTICHEAT garde la
# main ; CIDRE_EXE_SANS_ANTICHEAT=0 le coupe.
# --- exe sans anticheat : debut ---
SANS_AC=$(opt exe_sans_anticheat CIDRE_EXE_SANS_ANTICHEAT)
case $SANS_AC in
   ''|false) : ;;
   */*|*\\*) echo "    sans anticheat : « $SANS_AC » refuse (un nom de fichier, pas un chemin), on garde $PROG" >>"$JOURNAL" ;;
   *) if [ "$SANS_AC" = "$PROG" ]; then
         :
      elif [ -f "$DOSSIER/$SANS_AC" ]; then
         echo "    sans anticheat : $PROG remplace par $SANS_AC (hors ligne, sans anti-triche ; fichiers du jeu intacts)" >>"$JOURNAL"
         PROG=$SANS_AC
      else
         echo "    sans anticheat : $SANS_AC introuvable dans $DOSSIER, on garde $PROG" >>"$JOURNAL"
      fi ;;
esac
# --- exe sans anticheat : fin ---

# Reglages de FEX repris de Proton ARM64 (Steam Frame : FEX_Config.json et script
# proton d'experimental_11.0), meme architecture que la notre (arm64ec + FEX).
# Apres la table des lanceurs : le x87 se decide sur l'executable vraiment lance.
# Une variable FEX_* deja posee garde la main. Defauts livres : coupes (le
# comportement de FEX), en attendant les essais en jeu (etude-proton.md, §9.3).
#   fex_cache_disque (true ; CIDRE_FEX_CACHE_DISQUE=1) : FEX_DISKCACHE, le
#     code x86 traduit garde sur disque d'un lancement a l'autre (dans le prefixe,
#     %LOCALAPPDATA%\fex-emu ; 1 Gio au plus, vieilles entrees elaguees par FEX) :
#     moins de temps de JIT au chargement et en traversee, rien en regime.
#   fex_x87_reduit ("auto", true ; CIDRE_FEX_X87_REDUIT=1/0) : FEX
#     emule le x87 en double precision au lieu de 80 bits, beaucoup moins cher.
#     Valve le met a tous les jeux (sauf l'installeur de The Witcher 3) ; « auto »
#     le reserve aux executables 32 bits, les seuls a faire leurs calculs en x87.
#   fex_maxinst (500 comme Proton ; 0 = le defaut de FEX, 5000 ; CIDRE_FEX_MAXINST) :
#     taille maximale d'un bloc traduit. Des blocs courts se compilent vite (moins
#     de saccades) ; 500 est aussi le minimum des contournements Mono de FEX.
#   fex_multiblock (false ; CIDRE_FEX_MULTIBLOCK=0/1) : FEX_MULTIBLOCK=0, un bloc
#     traduit s'arrete au premier saut au lieu d'enchainer les branches d'une
#     fonction. Pour les jeux qui reecrivent ou reprotegent leur code sans cesse
#     (D2R) : FEX y retraduisait des blocs de 1 Mio en boucle et vidait son cache.
# --- reglages FEX : debut ---
if [ -z "${FEX_DISKCACHE:-}" ] && [ "$(opt fex_cache_disque CIDRE_FEX_CACHE_DISQUE)" = true ]; then
   export FEX_DISKCACHE=1
fi
if [ -z "${FEX_X87REDUCEDPRECISION:-}" ]; then
   case $(opt fex_x87_reduit CIDRE_FEX_X87_REDUIT) in
      true) export FEX_X87REDUCEDPRECISION=1 ;;
      auto) if est_pe32 "$DOSSIER/$PROG"; then export FEX_X87REDUCEDPRECISION=1; fi ;;
   esac
fi
MAXINST=${CIDRE_FEX_MAXINST:-$(profil fex_maxinst)}
case $MAXINST in
   ''|0|*[!0-9]*) : ;;
   *) [ -n "${FEX_MAXINST:-}" ] || export FEX_MAXINST=$MAXINST ;;
esac
if [ -z "${FEX_MULTIBLOCK:-}" ] && [ "$(opt fex_multiblock CIDRE_FEX_MULTIBLOCK)" = false ]; then
   export FEX_MULTIBLOCK=0
fi
# fex 0224 (sonnette de suspension retiree aux blocs de retour d'appel) neutralise
# par defaut : avec lui, Detroit place mal les yeux de ses personnages (M4, 22/10 :
# faux 3 passes sur 5, bon 4 sur 4 avec la sonnette remise). CIDRE_SONNETTE_RETOUR=0
# le reactive pour un essai.
# fex 0230 : scalaires SSE sans ins quand la moitie haute du xmm est connue nulle (multibloc) ; banc flottant
# 61 -> 98 % de Rosetta, temoins 30/30, PEAK sans changement ni defaut (23/10). CIDRE_HAUT_NUL=0 le coupe.
# Pile FEX de Diablo IV (fex_disque = true) : ni l'un ni l'autre, comme aux parties D4 du 08-11/11
# (partie_combo.sh, jamais avec eux) ; ils changent le code emis et entrent dans le seau du cache disque (CidreEnvCodegen) :
# 16/11, avec eux, D4 gele au demarrage sur un cache froid (STATUS_STACK_OVERFLOW du fil principal). Une valeur posee garde la main.
if [ "$(opt fex_disque CIDRE_FEX_DISQUE)" != true ]; then
   [ -n "${CIDRE_SONNETTE_RETOUR:-}" ] || export CIDRE_SONNETTE_RETOUR=1
   [ -n "${CIDRE_HAUT_NUL:-}" ] || export CIDRE_HAUT_NUL=2
fi
# Pile FEX de Diablo IV (INTEGRATION_D4.md), par fiche ; une variable deja posee garde la main :
#   fex_disque = true (CIDRE_FEX_DISQUE=1/0) : cache disque de blocs de Cidre (0366, 0452, 0475-0493), x86-64
#     seulement (ARM64EC : le client Battle.net 32 bits n'y entre pas, ce que FEX_DISKCACHE global cassait) ;
#     reglage des parties D4 du 11/11 : 256 Mio en memoire, blocs valides seulement, cle normale (la cle anonyme
#     brute recompilait tout a chaud), sans plafond de base, repere des pages armees sous verrou.
#   fex_smc_chaud = N (CIDRE_SMC_EN_LIGNE_CHAUD) : apres N SMC en ligne sur une page, elle est validee par CRC au
#     lieu d'etre piegee (0370 ; le fil de protection de D4 ecrit un octet par tour dans sa page RWX). D4 : 64.
# Jeu Battle.net : le client herite de l'environnement, et le xtajit.dll WOW64 du runtime 1.5.23 porte lui aussi le
# cache disque de Cidre (les parties D4 du 11/11 avaient un xtajit.dll sans lui) ; avec la cle normale
# (CLE_BRUTE=0), le client 32 bits se fige des son premier bloc (RtlWaitOnAddress, explorer jamais lance ; 16/11,
# temoin hors jeu : CIDRE_FEX_DISQUE=1 CIDRE_FEX_DISQUE_CLE_BRUTE=0 wine syswow64\notepad.exe). Le cache n'est donc
# pas allume par CIDRE_FEX_DISQUE, lu par tous les processus, mais par l'AppConfig de FEX du seul exe du jeu
# (DiskCache, DiskCacheMemorySize ; plus bas) ; ses autres reglages CIDRE_FEX_DISQUE_* restent dans l'environnement,
# inertes hors cache. Une variable CIDRE_FEX_DISQUE posee a la main garde la main.
FEX_DISQUE_JEU=non
if [ "$(opt fex_disque CIDRE_FEX_DISQUE)" = true ]; then
   if [ $BNET = oui ] && [ -z "${CIDRE_FEX_DISQUE:-}" ]; then FEX_DISQUE_JEU=oui; else export CIDRE_FEX_DISQUE=1; fi
   export CIDRE_FEX_DISQUE_MO=${CIDRE_FEX_DISQUE_MO:-256} CIDRE_FEX_DISQUE_VALIDES=${CIDRE_FEX_DISQUE_VALIDES:-1}
   export CIDRE_FEX_DISQUE_CLE_BRUTE=${CIDRE_FEX_DISQUE_CLE_BRUTE:-0} CIDRE_FEX_DISQUE_MAX_MO=${CIDRE_FEX_DISQUE_MAX_MO:-0}
   export CIDRE_ARME_RAPIDE=${CIDRE_ARME_RAPIDE:-0}
else
   unset CIDRE_FEX_DISQUE
fi
SMC_CHAUD=${CIDRE_SMC_EN_LIGNE_CHAUD:-$(profil fex_smc_chaud)}
case $SMC_CHAUD in ''|0|*[!0-9]*) unset CIDRE_SMC_EN_LIGNE_CHAUD ;; *) export CIDRE_SMC_EN_LIGNE_CHAUD=$SMC_CHAUD ;; esac
# --- reglages FEX : fin ---

# Ilot TSO (option ilot ; CIDRE_JOUER_ILOT=1/0 pour un essai) : l'executable du jeu tourne dans un vCPU de
# Hypervisor.framework, en TSO materiel et avec des sous-pages exactes de 4 Kio (tests/ilot.sh). Jeux Battle.net
# seulement pour l'instant : le client et le jeu partagent un wineserver, donc un runtime -- celui de l'ilot, ou son
# code dort pour tout autre processus que le jeu. Le runtime de l'ilot est refait s'il le faut (clone APFS du
# runtime de Cidre, quelques secondes) ; indisponible (Mac, hyperviseur, runtime, signature) : lancement hors ilot,
# dit au journal. Le prefixe est aligne (DLL lues sur le disque) client ferme, par battlenet.sh jouer.
# --- ilot : debut ---
ILOT_JEU=non
if [ "$(opt ilot CIDRE_JOUER_ILOT)" = true ]; then
   if [ $BNET != oui ]; then
      echo "    ilot    : demande, mais reserve aux jeux Battle.net pour l'instant ; lancement hors ilot" >>"$JOURNAL"
   else
      sh "$R/tests/ilot.sh" preparer >>"$JOURNAL" 2>&1 || true
      ILOT_DISPO=$(sh "$R/tests/ilot.sh" disponible 2>&1)
      if [ "$ILOT_DISPO" = oui ]; then
         ILOT_JEU=oui
         ILOT_RT=$(sh "$R/tests/ilot.sh" chemin)
         ILOT_J=0; [ "$(opt journal_detaille CIDRE_JOURNAL_DETAILLE)" != true ] || ILOT_J=1
         eval "$(CIDRE_ILOT_JOURNAL=$ILOT_J sh "$R/tests/ilot.sh" env "$PROG")"
         # WINE : etape2 lance le client par lui ; CIDRE_BNET_WINE : wineserver du prefixe ; WINE_ARM64 : installer_fex
         # (etape2, a chaque lancement) pose dans le prefixe le FEX de ce runtime, celui de l'ilot
         export WINE="$ILOT_RT/bin/wine" CIDRE_BNET_WINE="$ILOT_RT" WINE_ARM64="$ILOT_RT"
         # TSO logiciel coupe pour le seul jeu par son AppConfig (plus bas) ; le client Battle.net (WOW64, hors ilot,
         # meme environnement) garde le sien. Les garde-fous de FEX propres a l'ilot, 0288 (dmb autour des atomiques :
         # sans eux, ~60 000 inversions Dekker sur 200 000 au litmus) et 0289 (pas de ldp q sous TSO materiel), suivent
         # depuis FEX 0497 le TSOEnabled effectif (AppConfig compris) ; le seau du cache disque de FEX compte un TSO coupe
         # comme FEX_TSOENABLED=0 (seau des parties de dev inchange). Un xtajit64.dll sans 0497 (temoin « configuration
         # effective ») ne lit que getenv("FEX_TSOENABLED") == "0" : FEX_TSOENABLED=0 pour tout le prefixe, comme
         # 43e2094, au prix du TSO du client (16/11 18:2x : un rendu CEF 32 bits de Battle.net tombe, « Unhandled page
         # fault » ; litmus MP 32 bits sous WOW64 sans TSO : ~45 000 inversions sur 30 M, 0 avec). CIDRE_TSO explicite
         # garde la main.
         if [ -z "${CIDRE_TSO:-}" ]; then
            if grep -aqF '(configuration effective)' "$ILOT_RT/lib/wine/aarch64-windows/xtajit64.dll" 2>/dev/null; then
               unset FEX_TSOENABLED
            else
               export FEX_TSOENABLED=0
               echo "    ilot    : FEX sans 0497, TSO logiciel coupe pour tout le prefixe (client Battle.net compris)" >>"$JOURNAL"
            fi
         fi
         # Dans l'ilot, le bon reglage FEX est MaxInst 500 AVEC le multibloc (manches D2R du 24/10 : 6 a 13 trous de
         # plus de 150 ms contre 23 a 31 sans) ; fex_multiblock = false de la fiche ne vaut que hors ilot.
         # CIDRE_FEX_MULTIBLOCK explicite garde la main.
         [ -n "${CIDRE_FEX_MULTIBLOCK:-}" ] || unset FEX_MULTIBLOCK
         echo "    ilot    : $PROG dans l'ilot (TSO materiel, sous-pages exactes) ; runtime $ILOT_RT" >>"$JOURNAL"
      else
         echo "    ilot    : indisponible ($ILOT_DISPO) ; lancement hors ilot" >>"$JOURNAL"
      fi
   fi
fi
[ $BNET != oui ] || export CIDRE_ILOT_ALIGNEMENT=$([ $ILOT_JEU = oui ] && echo ilot || echo normal)
# --- ilot : fin ---
echo "    fex     : tso ${FEX_TSOENABLED:-1}${FEX_EXTENDEDVOLATILEMETADATA:+ sauf $FEX_EXTENDEDVOLATILEMETADATA}${FEX_VOLATILEMETADATAALLBLOCKS:+, metadonnee MSVC prise au mot}, cache disque ${FEX_DISKCACHE:-0}${CIDRE_FEX_DISQUE:+, cache disque cidre ${CIDRE_FEX_DISQUE_MO} Mio}${CIDRE_SMC_EN_LIGNE_CHAUD:+, smc chaud $CIDRE_SMC_EN_LIGNE_CHAUD}, x87 reduit ${FEX_X87REDUCEDPRECISION:-0}, MaxInst ${FEX_MAXINST:-5000}, multiblock ${FEX_MULTIBLOCK:-1}, sonnette retour ${CIDRE_SONNETTE_RETOUR:-0}, haut nul ${CIDRE_HAUT_NUL:-0}, hote ${FEX_HOSTFEATURES}" >>"$JOURNAL"
# Battle.net : le jeu part du client, qui herite de cet environnement -- et avec
# lui son CEF (page de connexion, controle de securite de Blizzard). Les blocs
# FEX de la fiche (MaxInst, multibloc), voulus pour le chargeur protege du jeu,
# ralentissaient le client : Diablo IV, 24/10 16:28, le controle
# « token-security-checkpoint » ne passait plus (11 s, puis la page du mot de
# passe ; 6 s et passe sans eux, a 15:47). Ils vont dans la configuration par
# programme de FEX, AppConfig/<exe du jeu>.json, lue par le seul processus du
# jeu (FEX_APP_CONFIG_LOCATION : un dossier du prefixe, en chemin Windows).
# --- fex du jeu battle.net : debut ---
# Dans l'ilot, le TSO est materiel : FEX sans TSO logiciel, pour le seul exe du jeu (le client, hors ilot, le garde).
if [ $BNET = oui ] && { [ -n "${FEX_MAXINST:-}" ] || [ -n "${FEX_MULTIBLOCK:-}" ] || [ "${ILOT_JEU:-non}" = oui ] || [ $FEX_DISQUE_JEU = oui ]; }; then
   FEXCFG=$WINEPREFIX/.cidre-fex
   mkdir -p "$FEXCFG/AppConfig"
   FEXSEP=
   { printf '{"Config":{'
     [ -z "${FEX_MAXINST:-}" ] || { printf '"MaxInst":"%s"' "$FEX_MAXINST"; FEXSEP=,; }
     [ -z "${FEX_MULTIBLOCK:-}" ] || { printf '%s"Multiblock":"%s"' "$FEXSEP" "$FEX_MULTIBLOCK"; FEXSEP=,; }
     [ "${ILOT_JEU:-non}" != oui ] || { printf '%s"TSOEnabled":"0"' "$FEXSEP"; FEXSEP=,; }
     # (cache disque de Cidre pour le jeu seul : DiskCacheMemorySize en octets, comme CIDRE_FEX_DISQUE_MO en Mio)
     [ $FEX_DISQUE_JEU != oui ] || printf '%s"DiskCache":"1","DiskCacheMemorySize":"%s"' "$FEXSEP" "$((CIDRE_FEX_DISQUE_MO << 20))"
     printf '}}\n'; } >"$FEXCFG/AppConfig/$PROG.json"
   export FEX_APP_CONFIG_LOCATION="Z:$(printf '%s' "$FEXCFG/" | tr '/' '\\')"
   echo "    fex     : MaxInst ${FEX_MAXINST:-5000}, multiblock ${FEX_MULTIBLOCK:-1}$([ "${ILOT_JEU:-non}" != oui ] || echo ', TSO logiciel coupe (ilot)')$([ $FEX_DISQUE_JEU != oui ] || echo ", cache disque ${CIDRE_FEX_DISQUE_MO} Mio") pour $PROG seul (AppConfig de FEX) ; le client Battle.net garde ceux de FEX" >>"$JOURNAL"
   unset FEX_MAXINST FEX_MULTIBLOCK
elif [ $BNET = oui ]; then
   # rien a dire a FEX pour ce jeu : un AppConfig d'un lancement precedent (TSOEnabled 0 de l'ilot, dangereux hors
   # ilot) ne doit pas rester
   rm -f "$WINEPREFIX/.cidre-fex/AppConfig/$PROG.json"
fi
# --- fex du jeu battle.net : fin ---

# Arguments propres au profil. A poser APRES la table des lanceurs, qui remet les
# arguments a zero quand elle remplace l'executable.
#   eac_untrusted : EAC online est un mur -> realm « Modded » via -eac-untrusted
#     (voir NOTES EAC).
if [ "$(opt eac_untrusted CIDRE_EAC_UNTRUSTED)" = true ]; then
   set -- "$@" -eac-untrusted
   echo "    profil : +-eac-untrusted" >>"$JOURNAL"
fi
#   arguments : options de ligne de commande du jeu, depuis sa fiche (ex.
#     "-force-gfx-direct" : PEAK en vrai D3D12 rend alors en 2 listes de commandes
#     par image au lieu de ~120, 32 -> 45 images/s au meme endroit, 2026-10-14).
#     Un environnement explicite (CIDRE_ARGUMENTS) garde la main ; une option deja
#     presente sur la ligne de commande n'est pas doublee (tests/arguments_jeu.sh).
ARGJ=${CIDRE_ARGUMENTS:-$(profil arguments)}
if [ -n "$ARGJ" ]; then
   AJOUTS=$(sh "$R/tests/arguments_jeu.sh" "$ARGJ" "$@")
   while IFS= read -r a; do
      [ -n "$a" ] && set -- "$@" "$a"
   done <<FIN_ARGUMENTS
$AJOUTS
FIN_ARGUMENTS
   echo "    profil : arguments du jeu : $ARGJ" >>"$JOURNAL"
fi

#   dependances : redistribuables que la fiche note (verbes facon winetricks,
#     import CrossOver). Aucun installeur ne les pose encore (profils/README.md,
#     « dependances ») : on les nomme au journal, pour qu'un jeu qui en meurt
#     le dise.
DEPS=$(profil dependances)
[ -z "$DEPS" ] || echo "    profil : dependances notees par la fiche, NON posees (pas d'installeur) : $DEPS" >>"$JOURNAL"

# Sauvegardes. Steam d'abord : si le jeu ecrit par l'API Remote Storage, ou
# declare a Steam Cloud un dossier pour macOS (le dossier du prefixe y est lie
# ici, avant le lancement), le client Steam de macOS synchronise lui-meme et
# Cidre ne copie rien. Sinon (Auto-Cloud declare pour Windows seulement : le
# client macOS ne resout pas ces racines), restauration depuis le dossier des
# copies de Cidre de ce qui y est plus recent. Non destructif, non bloquant.
# cf. tests/sync_saves_steam.sh, tests/lier_saves_steam.sh.
# Un jeu lance par `cidre play` (CIDRE_SEANCE=1), et non par le bouton de Steam :
# le client ne synchronise pas son nuage au lancement, seulement a la sortie.
# Une seance Steam au nom du jeu, ouverte puis fermee, declenche cette synchro
# (qui descend le nuage) et on attend sa fin : le jeu trouve des le premier
# lancement une sauvegarde faite ailleurs. ~1 s quand tout est a jour ; rien si
# le client est ferme ou hors ligne. cf. tests/seance_steam_cloud.sh.
if [ -n "$JEU" ] && [ "${CIDRE_SEANCE:-}" = 1 ] && [ "${CIDRE_SANS_STEAM:-}" != 1 ]; then
   sh "$R/tests/seance_steam_cloud.sh" "$JEU" 2>&1 | tee -a "$JOURNAL" || true
fi
# Et avant tout : la fin de la partie ne doit pas faire retirer du nuage des
# sauvegardes que ce Mac a perdues. La synchro de sortie du client, sans trace
# du lancement, retire du nuage tout fichier qu'il croit synchronise ici et que
# ses regles n'y trouvent plus. Une copie identique gardee par Cidre est remise
# en place ; sinon le jeu ne part pas (code 7), sauf accord explicite
# (`cidre play <id> --accord-nuage`). cf. tests/garde_nuage_steam.sh.
if [ -n "$JEU" ] && [ "${CIDRE_SEANCE:-}" = 1 ]; then
   g=$(sh "$R/tests/garde_nuage_steam.sh" "$JEU" ${CIDRE_ACCORD_NUAGE:+--accord} 2>&1) && gr=0 || gr=$?
   [ -z "$g" ] || printf '%s\n' "$g" | tee -a "$JOURNAL"
   [ $gr -eq 0 ] || exit 7
fi
if [ -n "$JEU" ]; then
   sh "$R/tests/sync_saves_steam.sh" "$JEU" restore >>"$JOURNAL" 2>&1 || true
fi

# macOS Game Mode : priorise CPU/GPU pour le jeu, reduit la latence manette/audio.
# Il s'active deja seul quand une app categorie « jeu » (nos cles Info.plist
# embarquees dans le binaire Wine) est au premier plan en vrai plein ecran -- d'ou
# le Space automatique ci-dessus. gamemode = true le FORCE en plus via
# gamepolicyctl (sans sudo) et le rend a « auto » a la sortie (trap), pour ne pas
# laisser le reglage colle apres le jeu. Si gamepolicyctl est absent, on ne force
# rien : l'activation automatique en plein ecran suffit.
# gamepolicyctl n'est PAS dans le PATH ni livre avec les Command Line Tools : il
# n'existe que sous Xcode.app (.../Developer/usr/bin). On le cherche donc la, en
# plus du PATH et du developer dir actif.
GAMEPOLICYCTL=$(command -v gamepolicyctl 2>/dev/null || true)
if [ -z "$GAMEPOLICYCTL" ]; then
   for c in "$(xcode-select -p 2>/dev/null)/usr/bin/gamepolicyctl" \
            /Applications/Xcode*.app/Contents/Developer/usr/bin/gamepolicyctl; do
      [ -x "$c" ] && GAMEPOLICYCTL=$c && break
   done
fi
if [ "$(opt gamemode CIDRE_GAME_MODE)" = true ] && [ -n "$GAMEPOLICYCTL" ]; then
   if "$GAMEPOLICYCTL" game-mode set on >>"$JOURNAL" 2>&1; then
      echo "    game mode : force on (rendu a auto a la sortie)" >>"$JOURNAL"
      trap '"$GAMEPOLICYCTL" game-mode set auto >>"$JOURNAL" 2>&1 || true' EXIT INT TERM
   else
      echo "    game mode : gamepolicyctl a echoue, on laisse l'auto" >>"$JOURNAL"
   fi
fi

# Reglages du jeu lui-meme ([reglages_jeu] de sa fiche dans la base de profils,
# cf. profils/README.md) : un jeu qui n'est jouable qu'avec ses propres options
# baissees (Expedition 33 : prereglage Moyen + resolution 66 %, x2,5). Poses une
# fois, apres la restauration des sauvegardes (qui peut ramener ce fichier
# de la copie) : des qu'ils sont ecrits -- ou deja en place -- on le note dans le
# profil utilisateur (reglages_jeu_appliques = true) et on n'y touche plus,
# l'utilisateur est libre de regler son jeu. Si le fichier n'existe pas encore
# (premier lancement), on reessaie la fois suivante. Jamais bloquant.
# Une entree qui porte un `id` (ajoutee a la fiche apres coup : la resolution
# redetectee une fois, 0141) atteint aussi un jeu deja marque : les `id` poses
# sont gardes dans reglages_jeu_ids, et une entree a `id` nouveau est posee une
# fois, sans reposer les autres.
# Une entree `toujours = true` est reposee a chaque lancement, meme sur un jeu
# deja marque : pour une cle que le jeu efface lui-meme apres l'avoir lue.
# Le temoin de la fiche depend aussi de l'API graphique (Expedition 33 : la carte
# vue n'est pas la meme en DXMT, en DXVK et en D3D12) : celui que le jeu a ecrit
# lors d'une partie dans cette voie est garde dans le profil, et remis avant le
# jeu quand une partie dans une autre voie l'a change -- sinon le jeu refait sa
# detection une minute apres le lancement et la partie se joue a ses reglages.
VOIE_TEMOIN=$D3D11
[ "$(opt dx12 CIDRE_DX12)" = true ] && VOIE_TEMOIN=d3d12
[ -z "$JEU" ] || sh "$R/tests/reglages_jeu.sh" "$JEU" temoin-remettre "$VOIE_TEMOIN" >>"$JOURNAL" 2>&1 || true
if [ -n "$JEU" ]; then
   REGL_FICHE=$(sh "$R/tests/fiche_profil.sh" reglages "$JEU" 2>/dev/null || true)
   IDS_FICHE=$(printf '%s\n' "$REGL_FICHE" | awk -F'\t' '$2 == "id" && !vu[$3]++ { printf "%s%s", (n++ ? "," : ""), $3 }')
   if [ "$(profil reglages_jeu_appliques)" != true ]; then
      sh "$R/tests/reglages_jeu.sh" "$JEU" >>"$JOURNAL" 2>&1 && RCR=0 || RCR=$?
      if [ "$RCR" -eq 0 ]; then
         sh "$R/tests/profil_cidre.sh" "$JEU" set reglages_jeu_appliques true >>"$JOURNAL" 2>&1 \
            && echo "    reglages du jeu : notes comme appliques (cidre unset $JEU reglages_jeu_appliques pour les reposer)" >>"$JOURNAL" || true
         [ -z "$IDS_FICHE" ] || sh "$R/tests/profil_cidre.sh" "$JEU" set reglages_jeu_ids "\"$IDS_FICHE\"" >>"$JOURNAL" 2>&1 || true
      fi
   else
      if [ -n "$IDS_FICHE" ]; then
         IDS_FAITS=$(profil reglages_jeu_ids)
         NOUVEAUX=$(awk -v f="$IDS_FICHE" -v d="$IDS_FAITS" 'BEGIN { n = split(f, a, ","); for (i = 1; i <= n; i++) if (index("," d ",", "," a[i] ",") == 0) print a[i] }')
         if [ -n "$NOUVEAUX" ]; then
            sh "$R/tests/reglages_jeu.sh" "$JEU" nouvelles "$IDS_FAITS" >>"$JOURNAL" 2>&1 && RCR=0 || RCR=$?
            if [ "$RCR" -eq 0 ]; then
               sh "$R/tests/profil_cidre.sh" "$JEU" set reglages_jeu_ids "\"$IDS_FICHE\"" >>"$JOURNAL" 2>&1 \
                  && echo "    reglages du jeu : nouvelles entrees de la fiche posees ($(echo $NOUVEAUX))" >>"$JOURNAL" || true
            fi
         fi
      fi
      # Les entrees `toujours = true` : reposees a chaque lancement, marqueur ou
      # non -- le jeu efface lui-meme ces cles (Demonologist reecrit son
      # Engine.ini sans [SystemSettings] des le demarrage). Rien a faire si la
      # fiche n'en a pas.
      if printf '%s\n' "$REGL_FICHE" | awk -F'\t' '$2 == "toujours" && $3 == "true" { t = 1 } END { exit !t }'; then
         sh "$R/tests/reglages_jeu.sh" "$JEU" toujours >>"$JOURNAL" 2>&1 || true
      fi
   fi
fi
# Le temoin de la fiche ([reglages_jeu_temoin]) : releve avant le jeu, compare a
# la sortie. S'il a change, le jeu a refait sa detection du materiel et repris
# ses propres reglages : on les reposera au lancement suivant (cf. reglages_jeu.sh).
TEMOIN=
[ -z "$JEU" ] || TEMOIN=$(sh "$R/tests/reglages_jeu.sh" "$JEU" temoin 2>/dev/null || true)

cd "$DOSSIER"
# Langue dans le fichier de reglages du jeu (outil-steam/langues.conf). Apres la
# restauration des sauvegardes, qui peut ramener ce meme fichier de la copie.
# En « auto », une fois par langue du Mac : la langue choisie ensuite dans le
# jeu n'est plus touchee.
echo "    langue  : $LANGUE_CODE ($([ "$LANGUE" = auto ] && echo "langue du Mac : $(langue mac)" || echo "profil")) -> locale ${CIDRE_LOCALE:-?}, Steam : langue du client" >>"$JOURNAL"
if [ -n "$LANGUE_CODE" ]; then
   if [ "$LANGUE" = auto ]; then sh "$R/tests/langue_jeu.sh" "$JEU" "$LANGUE_CODE" une-fois >>"$JOURNAL" 2>&1 || true
   else sh "$R/tests/langue_jeu.sh" "$JEU" "$LANGUE_CODE" >>"$JOURNAL" 2>&1 || true; fi
fi
# On ne fait PLUS exec : on attend la fin du jeu pour sauvegarder apres coup.
# `&& ... ||` : ce script est en `set -e`, et un jeu qui sort sur un code d'erreur
# (un plantage, un arret force) l'arretait ici meme, AVANT la sauvegarde ci-dessous.
[ -z "$JEU" ] || echo "    shaders : $(sh "$R/tests/etat_shaders.sh" etat "$JEU" "$VOIE_TEMOIN" 2>/dev/null | sed -n 's/^etat=//p')" >>"$JOURNAL"
# Le client Steam en arriere-plan pendant la partie, rendu a la sortie : 99 %
# d'un coeur releve sur le M1 le 2026-10-17, autant de moins pour le jeu sur un
# Mac a peu de coeurs de performance. Ce qu'il a pris pendant la partie va au
# journal. Si ce lanceur est tue, la veille s'en apercoit et rend la priorite.
# CIDRE_STEAM_ARRIERE_PLAN=0 : ne pas y toucher. cf. tests/client_steam_natif.sh.
ETAT_STEAM=
if [ "${CIDRE_SANS_STEAM:-}" != 1 ]; then
   ETAT_STEAM=${TMPDIR:-/tmp}/cidre-steam-discret.$$
   sh "$R/tests/client_steam_natif.sh" discret "$ETAT_STEAM" $$ >>"$JOURNAL" 2>&1 || true
fi
# Un jeu Battle.net part du client (--exec="launch <code>"), ouvert ici avec
# l'environnement prepare pour le jeu, et l'on attend la fin du jeu, pas celle
# du client (tests/battlenet.sh jouer).
if [ $BNET = oui ]; then
   CIDRE_BNET_JOURNAL=$JOURNAL CIDRE_OVERLAY_DYLIB= sh "$R/tests/battlenet.sh" jouer "$JEU" "$@" >>"$JOURNAL" 2>&1 && RC=0 || RC=$?
else
   # Dossier de travail de la configuration de lancement Steam (workingdir,
   # passe par `cidre play` : CIDRE_DOSSIER_TRAVAIL), quand il n'est pas celui
   # de l'executable -- Portal, Half-Life 2 : hl2.exe a la racine, lance depuis
   # bin. L'executable est alors donne par son chemin complet.
   LANCE=$PROG
   if [ -n "${CIDRE_DOSSIER_TRAVAIL:-}" ] && [ -d "$CIDRE_DOSSIER_TRAVAIL" ] &&
      [ "$(cd "$CIDRE_DOSSIER_TRAVAIL" && pwd -P)" != "$(pwd -P)" ]; then
      cd "$CIDRE_DOSSIER_TRAVAIL"
      LANCE=$DOSSIER/$PROG
      echo "    travail : $CIDRE_DOSSIER_TRAVAIL (configuration de lancement Steam)" >>"$JOURNAL"
   fi
   CIDRE_OVERLAY_DYLIB=$OVERLAY sh "$R/tests/etape2_pile_arm64ec.sh" "$LANCE" "$@" >>"$JOURNAL" 2>&1 && RC=0 || RC=$?
fi
[ -z "$ETAT_STEAM" ] || sh "$R/tests/client_steam_natif.sh" rendre "$ETAT_STEAM" >>"$JOURNAL" 2>&1 || true
# Le jeu est sorti : le client de service n'a plus de raison d'etre. Une fois
# constate que plus rien du jeu ne tourne dans le prefixe, on l'arrete, et le
# wineserver s'en va avec ses services. Jamais un processus du jeu. Avant les
# reglages du jeu : un wineserver en vie leur interdit le registre.
# (Battle.net : le client reste ouvert, `cidre battlenet arreter` le ferme)
[ $BNET = oui ] || sh "$R/tests/fin_de_partie.sh" >>"$JOURNAL" 2>&1 || true
[ -z "$JEU" ] || sh "$R/tests/reglages_jeu.sh" "$JEU" temoin-change "$TEMOIN" "$VOIE_TEMOIN" >>"$JOURNAL" 2>&1 || true
# Ce que le jeu a eu le temps de compiler : la voie, la duree de la partie, le
# macOS et le Cidre du moment (tests/etat_shaders.sh), pour annoncer au
# prochain lancement s'il faudra encore compiler (`cidre play --json`, Verger).
[ -z "$JEU" ] || sh "$R/tests/etat_shaders.sh" noter "$JEU" "$VOIE_TEMOIN" "$DEBUT_EPOCH" >>"$JOURNAL" 2>&1 || true
[ -z "$PREP_DEBUT" ] || sh "$R/tests/preparer_shaders.sh" noter "$JEU" "$PREP_DEBUT" >>"$JOURNAL" 2>&1 || true
# Sorti sur une erreur : le code seul n'aide personne. tests/expliquer_sortie.sh
# lit le journal de ce lancement, reconnait les signatures connues (client Steam
# ferme, pas d'affichage, DLL manquante, prefixe abime, plantage...) et ecrit
# « cause probable » et « a faire », au journal et sur la sortie (Verger les
# affiche a la place du code).
# Un jeu lance en DXMT qui l'a refuse au demarrage (DXGI_ERROR_UNSUPPORTED) :
# tests/repli_dxmt.sh enregistre d3d11 = dxvk pour ce jeu, et on l'explique
# meme si le jeu est sorti sur 0 (fenetre d'erreur fermee par le joueur).
REPLI=
if [ -n "$JEU" ] && [ "$D3D11" = dxmt ]; then
   REPLI=$(sh "$R/tests/repli_dxmt.sh" "$JEU" "$JOURNAL" 2>/dev/null || true)
   [ -z "$REPLI" ] || echo "$REPLI" | tee -a "$JOURNAL"
fi
# Un code que la fiche dit normal pour ce jeu (sortie_normale, tests/sortie_normale.sh),
# apres assez de temps de jeu : une ligne au journal, qui reste tel quel, et une
# sortie sur 0 -- pas d'alerte dans Verger. Fahrenheit sort sur 1 a chaque
# fermeture par son menu, partie sauvegardee.
if [ $RC -ne 0 ] && [ -n "$JEU" ] && [ -z "$REPLI" ] \
   && NORMALE=$(sh "$R/tests/sortie_normale.sh" "$RC" "$(( $(date +%s) - DEBUT_EPOCH ))" "$(opt sortie_normale CIDRE_SORTIE_NORMALE)" "$(profil sortie_normale_apres)" 2>/dev/null); then
   echo "$NORMALE" | tee -a "$JOURNAL"
   RC=0
fi
if [ $RC -ne 0 ] || [ -n "$REPLI" ]; then
   [ $RC -eq 0 ] || echo "    le jeu s'est termine sur le code $RC" | tee -a "$JOURNAL"
   [ "${CIDRE_SANS_STEAM:-}" != 1 ] || export CIDRE_CLIENT_STEAM_ETAT=inconnu
   CIDRE_JEU="$JEU" sh "$R/tests/expliquer_sortie.sh" "$RC" "$JOURNAL" 2>/dev/null | tee -a "$JOURNAL" || true
fi

# Apres la sortie du jeu (meme en cas de crash : l'etat tel quel) : copie vers
# le dossier de Cidre, ou, si Steam synchronise ce jeu, ce que son client dit
# avoir envoye. Non bloquant.
if [ -n "$JEU" ]; then
   CIDRE_SAVES_DEPUIS=$DEBUT_EPOCH sh "$R/tests/sync_saves_steam.sh" "$JEU" backup >>"$JOURNAL" 2>&1 || true
fi
exit $RC
}
