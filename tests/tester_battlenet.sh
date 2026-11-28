#!/bin/sh
# Teste les jeux Battle.net de Cidre (tests/battlenet.sh, `cidre list/info/play/
# rm` sur un id bnet-*) sur un prefixe fabrique : registre avec les cles
# Uninstall de l'Agent, client et jeux factices. Rien n'est lance, ni Wine ni
# Battle.net ; le dossier de Cidre de l'utilisateur n'est pas touche.
#   sh tests/tester_battlenet.sh
set -u
R=$(cd "$(dirname "$0")/.." && pwd)
B="$R/tests/battlenet.sh"
T=$(mktemp -d "${TMPDIR:-/tmp}/tester-battlenet.XXXXXX")
trap 'rm -rf "$T"' EXIT
# (chemin reel : cidre compare les chemins des disques a /Volumes resolu)
T=$(cd "$T" && pwd -P)
export CIDRE_DIR="$T/cidre" CIDRE_SAVES_DIR="$T/copies" CIDRE_VOLUMES="$T/Volumes"
# (le journal du client aussi : sinon le temoin ecrit dans build/logs/battlenet-client.log)
export CIDRE_BNET_JOURNAL_CLIENT="$T/battlenet-client.log"
mkdir -p "$CIDRE_DIR" "$CIDRE_VOLUMES"
nb=0; ko=0
ok()   { nb=$((nb + 1)); echo "  ok   $1"; }
echec() { nb=$((nb + 1)); ko=$((ko + 1)); echo "  KO   $1" >&2; }
verif() { # <libelle> <attendu> <obtenu>
   if [ "$2" = "$3" ]; then ok "$1"; else echec "$1 : attendu « $2 », obtenu « $3 »"; fi
}
contient() { # <libelle> <motif> <texte>
   case $3 in *"$2"*) ok "$1" ;; *) echec "$1 : « $2 » absent de « $3 »" ;; esac
}
absent() { # <libelle> <motif> <texte>
   case $3 in *"$2"*) echec "$1 : « $2 » present dans « $3 »" ;; *) ok "$1" ;; esac
}

# --- le prefixe fabrique -----------------------------------------------------
P="$T/pfx-battlenet"; export CIDRE_BNET_PREFIXE="$P"
PF="$P/drive_c/Program Files (x86)"
mkdir -p "$PF/Battle.net" "$PF/Diablo II Resurrected" "$PF/Truc" "$P/dosdevices" "$T/disque-d/Jeux/Diablo IV" \
   "$P/drive_c/users/joueur/AppData/Roaming/Battle.net" "$P/drive_c/users/joueur/Saved Games/Diablo II Resurrected"
ln -s "$T/disque-d" "$P/dosdevices/d:"
printf 'MZ' >"$PF/Battle.net/Battle.net.exe"
printf 'MZ' >"$PF/Diablo II Resurrected/D2R.exe"
dd if=/dev/zero of="$PF/Diablo II Resurrected/data.casc" bs=1024 count=64 2>/dev/null
printf 'MZ' >"$PF/Truc/Truc.exe"
printf 'MZ' >"$T/disque-d/Jeux/Diablo IV/Diablo IV.exe"
printf 'perso' >"$P/drive_c/users/joueur/Saved Games/Diablo II Resurrected/Lucas.d2s"
U='\\"C:\\\\ProgramData\\\\Battle.net\\\\Agent\\\\Blizzard Uninstaller.exe\\" --lang=frFR'
cat >"$P/system.reg" <<EOF
WINE REGISTRY Version 2

[Software\\\\Microsoft\\\\Windows\\\\CurrentVersion\\\\Uninstall\\\\Steam] 1792100000
"DisplayName"="Steam"
"InstallLocation"="C:\\\\Program Files (x86)\\\\Steam"
"Publisher"="Valve Corporation"
"UninstallString"="C:\\\\Program Files (x86)\\\\Steam\\\\uninstall.exe"

[Software\\\\Wow6432Node\\\\Microsoft\\\\Windows\\\\CurrentVersion\\\\Uninstall\\\\Battle.net] 1792338696
"DisplayIcon"="C:\\\\Program Files (x86)\\\\Battle.net\\\\Battle.net.exe"
"DisplayName"="Battle.net"
"InstallLocation"="C:\\\\Program Files (x86)\\\\Battle.net"
"Publisher"="Blizzard Entertainment"
"UninstallString"="$U --uid=battle.net --displayname=\\"Battle.net\\""

[Software\\\\Wow6432Node\\\\Microsoft\\\\Windows\\\\CurrentVersion\\\\Uninstall\\\\Diablo II Resurrected] 1792404867
"DisplayIcon"="C:\\\\Program Files (x86)\\\\Diablo II Resurrected\\\\D2R.exe"
"DisplayName"="Diablo II Resurrected"
"InstallLocation"="C:\\\\Program Files (x86)\\\\Diablo II Resurrected"
"Publisher"="Blizzard Entertainment"
"UninstallString"="$U --uid=osi --displayname=\\"Diablo II Resurrected\\""

[Software\\\\Wow6432Node\\\\Microsoft\\\\Windows\\\\CurrentVersion\\\\Uninstall\\\\Diablo IV] 1792404900
"DisplayName"="Diablo IV"
"InstallLocation"="D:\\\\Jeux\\\\Diablo IV\\\\"
"Publisher"="Blizzard Entertainment"
"UninstallString"="$U --uid=fenris --displayname=\\"Diablo IV\\""

[Software\\\\Wow6432Node\\\\Microsoft\\\\Windows\\\\CurrentVersion\\\\Uninstall\\\\Truc] 1792404950
"DisplayIcon"="C:\\\\Program Files (x86)\\\\Truc\\\\Truc.exe"
"DisplayName"="Truc de Blizzard"
"InstallLocation"="C:\\\\Program Files (x86)\\\\Truc"
"Publisher"="Blizzard Entertainment"
"UninstallString"="$U --uid=truc --displayname=\\"Truc\\""

[Software\\\\Microsoft\\\\Windows\\\\CurrentVersion\\\\Uninstall\\\\Diablo II Resurrected] 1792404867
"InstallLocation"="C:\\\\Program Files (x86)\\\\Diablo II Resurrected"
"UninstallString"="$U --uid=osi"
EOF
CFG="$P/drive_c/users/joueur/AppData/Roaming/Battle.net/Battle.net.config"
printf '{\n    "Client": {\n        "GameLaunchWindowBehavior": "2",\n        "AutoLogin": "true"\n    }\n}\n' >"$CFG"
champ() { sh "$B" jeux | awk -F'\t' -v i="$1" -v n="$2" '$1 == i { print $n }'; }

echo "== battlenet.sh jeux : les cles Uninstall de l'Agent"
verif "ids (ni le client, ni Steam, sans doublon)" "bnet-osi bnet-fen bnet-truc" "$(sh "$B" jeux | cut -f1 | paste -sd ' ' -)"
verif "nom de la table" "Diablo II: Resurrected" "$(champ bnet-osi 2)"
verif "dossier C:" "$PF/Diablo II Resurrected" "$(champ bnet-osi 3)"
verif "code" "OSI" "$(champ bnet-osi 4)"
verif "uid" "osi" "$(champ bnet-osi 5)"
verif "executable de la table" "$PF/Diablo II Resurrected/D2R.exe" "$(champ bnet-osi 6)"
verif "taille (octets, par 1 Kio)" 1 "$([ "$(champ bnet-osi 7)" -ge 65536 ] && echo 1)"
verif "dossier D: (dosdevices, sans barre finale)" "$P/dosdevices/d:/Jeux/Diablo IV" "$(champ bnet-fen 3)"
verif "D4 : code Fen" "Fen" "$(champ bnet-fen 4)"
verif "uid inconnu : nom du registre" "Truc de Blizzard" "$(champ bnet-truc 2)"
verif "uid inconnu : pas de code" "" "$(champ bnet-truc 4)"
verif "uid inconnu : executable de DisplayIcon" "$PF/Truc/Truc.exe" "$(champ bnet-truc 6)"
verif "sans prefixe : aucun jeu" "" "$(CIDRE_BNET_PREFIXE="$T/rien" sh "$B" jeux)"

echo "== prefixe et etat"
verif "prefixe : CIDRE_BNET_PREFIXE" "$P" "$(sh "$B" prefixe)"
printf '%s\n' "$T/ailleurs" >"$CIDRE_DIR/battlenet.prefixe"
verif "prefixe : battlenet.prefixe" "$T/ailleurs" "$(CIDRE_BNET_PREFIXE= sh "$B" prefixe)"
rm -f "$CIDRE_DIR/battlenet.prefixe"
verif "prefixe : defaut" "$R/wine/pfx-battlenet" "$(CIDRE_BNET_PREFIXE= sh "$B" prefixe)"
CIDRE_BNET_PREFIXE= sh "$B" prefixe "$T/rien" >/dev/null 2>&1; verif "prefixe <chemin> : dossier absent refuse" 1 $?
mkdir -p "$T/vide"; CIDRE_BNET_PREFIXE= sh "$B" prefixe "$T/vide" >/dev/null 2>&1; verif "prefixe <chemin> : sans client refuse" 1 $?
CIDRE_BNET_PREFIXE= sh "$R/cidre" battlenet prefixe "$P" >/dev/null
verif "prefixe <chemin> : retenu" "$P" "$(CIDRE_BNET_PREFIXE= sh "$B" prefixe)"
CIDRE_BNET_PREFIXE= sh "$B" prefixe defaut >/dev/null
verif "prefixe defaut : oublie" "$R/wine/pfx-battlenet" "$(CIDRE_BNET_PREFIXE= sh "$B" prefixe)"
e=$(sh "$B" etat --json)
contient "etat : installe" '"installe":true' "$e"
contient "etat : ferme" '"ouvert":false,"pour":null,"jeu":null' "$e"
contient "etat : trois jeux" '"jeux":3' "$e"
contient "etat sans client" '"installe":false' "$(CIDRE_BNET_PREFIXE="$T/rien" sh "$B" etat --json)"
verif "pids : serveur arrete, rien" "" "$(sh "$B" pids)"

echo "== preparer et jouer, client ferme"
r=$(sh "$B" preparer bnet-osi); rc=$?
verif "preparer : code 0" 0 "$rc"
contient "preparer : GameLaunchWindowBehavior remis" "2 -> 0" "$r"
contient "Battle.net.config : 0" '"GameLaunchWindowBehavior": "0"' "$(cat "$CFG")"
contient "Battle.net.config : le reste garde" '"AutoLogin": "true"' "$(cat "$CFG")"
verif "preparer : rien la seconde fois" "" "$(sh "$B" preparer bnet-osi)"
# la cle Run du client : wineboot ouvrirait le client hors du jeu
printf 'WINE REGISTRY Version 2\n\n[Software\\\\Microsoft\\\\Windows\\\\CurrentVersion\\\\Run] 1792338725\n"Battle.net"="\\"C:\\\\Program Files (x86)\\\\Battle.net\\\\Battle.net.exe\\" --autostarted"\n"Autre"="autre.exe"\n' >"$P/user.reg"
r=$(sh "$B" preparer bnet-osi)
contient "preparer : demarrage automatique retire" "demarrage automatique du client retire" "$r"
absent "user.reg : plus de Battle.net sous Run" '"Battle.net"=' "$(cat "$P/user.reg")"
contient "user.reg : les autres valeurs gardees" '"Autre"="autre.exe"' "$(cat "$P/user.reg")"
verif "preparer : rien a retirer ensuite" "" "$(sh "$B" preparer bnet-osi)"

echo "== preparer : arguments du jeu dans Battle.net.config (AdditionalLaunchArguments)"
# un Battle.net.config comme celui du client : CRLF, un bloc par jeu sous Games
printf '{\r\n    "Client": {\r\n        "GameLaunchWindowBehavior": "0"\r\n    },\r\n    "Games": {\r\n        "battle_net": {\r\n            "ServerUid": "battle.net",\r\n            "Resumable": "false"\r\n        },\r\n        "osi": {\r\n            "ServerUid": "osi",\r\n            "LastPlayed": "1792590581"\r\n        }\r\n    }\r\n}\r\n' >"$CFG"
aa() { awk '/"osi": \{/ { b = 1 } b && /AdditionalLaunchArguments/ { v = $0; sub(/^[^:]*: *"/, "", v); sub(/",?\r?$/, "", v); print v; exit } b && /^ *}/ { exit }' "$CFG"; }
json_ok() { python3 -I -c 'import json, sys; json.load(open(sys.argv[1])); print("ok")' "$CFG" 2>&1; }
r=$(CIDRE_ARGUMENTS="-a -b" sh "$B" preparer bnet-osi)
verif "arguments : poses" "-a -b" "$(aa)"
contient "arguments : dit au journal" "arguments du jeu pour osi" "$r"
verif "arguments : ce que Cidre a ajoute, retenu" "-a -b" "$(cat "$P/.cidre-bnet-args/osi" 2>/dev/null)"
verif "arguments : JSON valide" "ok" "$(json_ok)"
verif "arguments : CRLF garde" "$(grep -c . "$CFG")" "$(grep -c "$(printf '\r')\$" "$CFG")"
verif "arguments : un seul AdditionalLaunchArguments" 1 "$(grep -c AdditionalLaunchArguments "$CFG")"
verif "arguments : rien de plus la seconde fois" "" "$(CIDRE_ARGUMENTS="-a -b" sh "$B" preparer bnet-osi)"
# l'utilisateur ajoute les siens devant (reglage du client) ; Cidre ne retire que sa part
sed -i '' 's/"AdditionalLaunchArguments": "-a -b"/"AdditionalLaunchArguments": "-u -a -b"/' "$CFG"
CIDRE_ARGUMENTS="-c" sh "$B" preparer bnet-osi >/dev/null
verif "arguments : part de l'utilisateur gardee, celle de Cidre changee" "-u -c" "$(aa)"
CIDRE_ARGUMENTS= sh "$B" preparer bnet-osi >/dev/null
verif "arguments : plus rien de Cidre, la part de l'utilisateur reste" "-u" "$(aa)"
[ ! -e "$P/.cidre-bnet-args/osi" ] && ok "arguments : plus rien de retenu" || echec "arguments : marque restee"
# l'utilisateur a tout remplace : sa valeur reste, une option deja la n'est pas doublee
sed -i '' 's/"AdditionalLaunchArguments": "-u"/"AdditionalLaunchArguments": "-z"/' "$CFG"
CIDRE_ARGUMENTS="-z -y" sh "$B" preparer bnet-osi >/dev/null
verif "arguments : option de l'utilisateur pas doublee" "-z -y" "$(aa)"
# ceux de la ligne de commande (`cidre play <id> -- ...`), puis ceux de la fiche
CIDRE_ARGUMENTS="-a" sh "$B" preparer bnet-osi -w >/dev/null
verif "arguments : ligne de commande puis fiche" "-z -w -a" "$(aa)"
r=$(CIDRE_ARGUMENTS='-q"x' sh "$B" preparer bnet-osi)
contient "arguments : guillemet refuse" "refuses" "$r"
verif "arguments : valeur gardee apres refus" "-z -w -a" "$(aa)"
verif "arguments : JSON toujours valide" "ok" "$(json_ok)"
contient "arguments : les autres cles intactes" '"LastPlayed": "1792590581"' "$(cat "$CFG")"
contient "arguments : jeu absent de Games" "absent de Battle.net.config" "$(CIDRE_ARGUMENTS=-a sh "$B" preparer bnet-fen)"
printf '{\n    "Client": {\n        "GameLaunchWindowBehavior": "0",\n        "AutoLogin": "true"\n    }\n}\n' >"$CFG"
rm -rf "$P/.cidre-bnet-args"
sh "$B" jouer bnet-truc >/dev/null; verif "jouer sans code : 2" 2 $?
CIDRE_BNET_PREFIXE="$T/rien" sh "$B" preparer bnet-osi >/dev/null 2>&1; verif "preparer sans client : 5" 5 $?
verif "arreter sans client ouvert" "Battle.net n'etait pas ouvert." "$(sh "$B" arreter)"

# Facultatif (CIDRE_ESSAI_PROCESSUS=1), et seulement sur une machine ou rien ne
# tourne sous Wine : les faux processus portent des noms Windows et un faux
# wineserver, que les manches d'autres sessions pourraient voir ou arreter.
if [ "${CIDRE_ESSAI_PROCESSUS:-}" != 1 ]; then
   echo "== jouer : client et jeu factices -- saute (CIDRE_ESSAI_PROCESSUS=1 pour l'essayer)"
elif pgrep -x wineserver >/dev/null 2>&1 || ps -axo comm= | grep -qi '\.exe'; then
   echo "== jouer : client et jeu factices -- saute : un wineserver ou un programme Windows tourne deja"
else
echo "== jouer : client et jeu factices (processus nommes comme sous Wine, serveur du prefixe simule)"
# un jeu d'essai, au nom que rien d'autre ne porte
mkdir -p "$PF/Essai" && printf 'MZ' >"$PF/Essai/CidreEssai.exe"
{ cat "$R/outil-steam/battlenet.conf"; printf 'essai\tESSAI\tCidreEssai.exe\tEssai Cidre\n'; } >"$T/battlenet.conf"
printf '\n[Software\\\\Wow6432Node\\\\Microsoft\\\\Windows\\\\CurrentVersion\\\\Uninstall\\\\Essai] 1\n"InstallLocation"="C:\\\\Program Files (x86)\\\\Essai"\n"UninstallString"="%s --uid=essai"\n' "$U" >>"$P/system.reg"
export CIDRE_BNET_TABLE="$T/battlenet.conf"
# Un « wineserver » (pgrep -x) et la socket du serveur du prefixe ; le client et
# le jeu sont des `sleep` qui portent le nom Windows de leur executable et
# tiennent un fichier du dossier du serveur, comme les processus de Wine.
SRV=/tmp/.wine-$(id -u)/server-$(stat -f '%Xd-%Xi' "$P")
mkdir -p "$T/bin" "$SRV" && cp /bin/sleep "$T/bin/wineserver" && touch "$SRV/lock"
# (une copie de /bin/sleep sans signature est tuee par macOS au lancement : la re-signer)
codesign -f -s - "$T/bin/wineserver" 2>/dev/null
python3 -c 'import socket, sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$SRV/socket"
"$T/bin/wineserver" 300 & FAUX_SERVEUR=$!
# (les faux processus par leur pid : leur ligne de commande ne dit pas $T)
faux_arreter() { kill $(cat "$T/client.pid" "$T/jeux.pid" 2>/dev/null) 2>/dev/null; rm -f "$T/client.pid" "$T/jeux.pid"; }
trap 'faux_arreter; kill $FAUX_SERVEUR 2>/dev/null; rm -rf "$SRV" "$T"' EXIT
cat >"$T/etape2.sh" <<'FIN'
#!/bin/sh
# etape2_pile_arm64ec.sh factice : note ses arguments, ouvre le « client » s'il ne
# l'est pas -- avec, comme sous Wine, le start.exe qui l'ouvre et l'Agent (chemin a
# barres obliques), qui ne sont pas des jeux -- puis lance le « jeu » une seconde
# plus tard (CIDRE_ESSAI_JEU s) -- ou rien (CIDRE_ESSAI_JEU=0).
printf '%s|' "$@" >>"$CIDRE_ESSAI/args"; echo >>"$CIDRE_ESSAI/args"
if ! kill -0 "$(cat "$CIDRE_ESSAI/client.pid" 2>/dev/null)" 2>/dev/null; then
   /bin/bash -c 'exec -a "C:\Program Files (x86)\Battle.net\Battle.net.exe" /bin/sleep '"${CIDRE_ESSAI_CLIENT:-120}"' 3<"$0/lock"' "$CIDRE_ESSAI_SRV" &
   echo $! >"$CIDRE_ESSAI/client.pid"
   /bin/bash -c 'exec -a "start.exe" /bin/sleep '"${CIDRE_ESSAI_CLIENT:-120}"' 3<"$0/lock"' "$CIDRE_ESSAI_SRV" &
   echo $! >>"$CIDRE_ESSAI/jeux.pid"
   /bin/bash -c 'exec -a "C:/ProgramData/Battle.net/Agent/Agent.9824/Agent.exe" /bin/sleep '"${CIDRE_ESSAI_CLIENT:-120}"' 3<"$0/lock"' "$CIDRE_ESSAI_SRV" &
   echo $! >>"$CIDRE_ESSAI/jeux.pid"
fi
[ "${CIDRE_ESSAI_JEU:-8}" = 0 ] && exit 0
sleep 1
/bin/bash -c 'exec -a "C:\Program Files (x86)\Essai\CidreEssai.exe" /bin/sleep '"${CIDRE_ESSAI_JEU:-8}"' 3<"$0/lock"' "$CIDRE_ESSAI_SRV" &
echo $! >>"$CIDRE_ESSAI/jeux.pid"
FIN
export CIDRE_BNET_ETAPE2="$T/etape2.sh" CIDRE_ESSAI="$T" CIDRE_ESSAI_SRV="$SRV"
J="$T/journal.log"
sh "$B" jouer bnet-essai >"$J" 2>&1; rc=$?
verif "jouer : code 0" 0 "$rc"
contient "jouer : client ouvert" "ouverture du client" "$(cat "$J")"
contient "jouer : jeu vu" "CidreEssai.exe demarre apres" "$(cat "$J")"
contient "jouer : jeu sorti, client garde" "CidreEssai.exe sorti apres" "$(cat "$J")"
verif "jouer : arguments du client" 'C:\Program Files (x86)\Battle.net\Battle.net.exe|--in-process-gpu|--exec=launch ESSAI|' "$(head -1 "$T/args")"
verif "marque : pour" "pour=bnet-essai" "$(head -1 "$P/.cidre-client")"
e=$(sh "$B" etat --json)
contient "etat : client ouvert pour le jeu" '"ouvert":true,"pour":"bnet-essai","jeu":null' "$e"
contient "pids : le client" " $(cat "$T/client.pid") " " $(sh "$B" pids | tr '\n' ' ') "
verif "pids : client, start.exe et Agent" 3 "$(sh "$B" pids | wc -l | tr -d ' ')"
contient "jouer : start.exe et l'Agent ne sont pas le jeu" "CidreEssai.exe demarre apres" "$(grep demarre "$J")"
verif "preparer : meme jeu, client garde" "    battlenet : client deja ouvert pour ce jeu" "$(sh "$B" preparer bnet-essai)"
sh "$B" jouer bnet-essai >"$J" 2>&1; rc=$?
verif "jouer 2 : code 0" 0 "$rc"
contient "jouer 2 : client garde, lancement demande" "client deja ouvert pour ce jeu, lancement de ESSAI demande" "$(cat "$J")"
verif "jouer 2 : un seul client" 1 "$(sh "$B" etat | grep -c 'ouvert')"
# un jeu en cours : ni preparer, ni arreter
CIDRE_ESSAI_JEU=20 sh "$T/etape2.sh" x; sleep 2
sh "$B" preparer bnet-fen >/dev/null; verif "preparer pendant un jeu : 4" 4 $?
sh "$B" arreter >/dev/null 2>&1; verif "arreter pendant un jeu : 4" 4 $?
contient "etat : en jeu (sans pid, sans start.exe ni Agent)" '"jeu":"CidreEssai.exe"' "$(sh "$B" etat --json)"
faux_arreter; rm -f "$P/.cidre-client"; sleep 1
# un client qui se ferme sans lancer le jeu
CIDRE_ESSAI_JEU=0 CIDRE_ESSAI_CLIENT=3 sh "$B" jouer bnet-essai >"$J" 2>&1; rc=$?
verif "client ferme avant le jeu : 6" 6 "$rc"
contient "client ferme avant le jeu : message" "s'est ferme avant CidreEssai.exe" "$(cat "$J")"
unset CIDRE_BNET_TABLE CIDRE_BNET_ETAPE2
fi

echo "== cidre list / info : la source battlenet"
C="$R/cidre"
l=$(sh "$C" list --json)
contient "list : bnet-osi" '{"id":"bnet-osi","appid":null,"nom":"Diablo II: Resurrected","plateforme":"windows","lancement":"cidre","source":"battlenet","installe":true,"wrapper":null' "$l"
contient "list : en ligne" '"emplacement":null,"en_ligne":true' "$(printf '%s\n' "$l" | grep '"bnet-osi"')"
contient "list : bnet-fen (disque D:)" '"id":"bnet-fen"' "$l"
# le contrat des jeux Steam : les memes lignes, qu'il y ait des jeux Battle.net ou non
norm() { grep -v '"bnet-' | sed 's/},$/}/'; }
# (avec le dossier de Cidre de l'utilisateur, lu seulement : ses jeux Cidre)
sans=$(CIDRE_DIR= CIDRE_BNET_PREFIXE="$T/rien" sh "$C" list --json | norm)
verif "list : jeux Steam inchanges" "$sans" "$(CIDRE_DIR= sh "$C" list --json | norm)"
contient "list : des jeux Steam ou Cidre" '"appid":' "$sans"
i=$(sh "$C" info bnet-osi --json)
contient "info : source" '"source":"battlenet"' "$i"
contient "info : fiche livree" '"lanceur":"battlenet"' "$i"
contient "info : options de la fiche" '"knowndlls":"d3d12 d3d12core"' "$i"
contient "info : sauvegardes connues" '"sauvegardes":true' "$i"
contient "list texte" "Cidre (Battle.net)" "$(sh "$C" list)"
i=$(sh "$C" info bnet-fen --json)
contient "info fen : fiche D4" '"exe":"Diablo IV.exe"' "$i"
contient "info fen : vkd3d-proton devant l'Agility SDK" '"knowndlls":"d3d12 d3d12core"' "$i"
contient "info fen : blocs FEX courts" '"fex_maxinst":500' "$i"
sh "$C" info bnet-inconnu >/dev/null 2>&1; verif "info : id inconnu" 1 $?

echo "== cidre rm / play"
r=$(sh "$C" rm bnet-osi 2>&1); rc=$?
verif "rm : refuse" 1 "$rc"
contient "rm : par le client" "depuis le client" "$r"
[ -f "$PF/Diablo II Resurrected/D2R.exe" ] && ok "rm : jeu intact" || echec "rm : jeu efface"
r=$(sh "$C" play bnet-truc 2>&1); rc=$?
verif "play sans code : 1" 1 "$rc"
contient "play sans code : message" "code de lancement" "$r"

echo "== disque debranche"
mkdir -p "$T/Volumes/SSK/Jeux/D2R"
rm -rf "$PF/Diablo II Resurrected"; ln -s "$T/Volumes/SSK/Jeux/D2R" "$PF/Diablo II Resurrected"
printf 'MZ' >"$T/Volumes/SSK/Jeux/D2R/D2R.exe"
contient "branche : en ligne" '"en_ligne":true' "$(sh "$C" list --json | grep '"bnet-osi"')"
rm -rf "$T/Volumes/SSK"
l=$(sh "$C" list --json | grep '"bnet-osi"')
contient "debranche : en ligne false" '"en_ligne":false' "$l"
contient "debranche : toujours windows" '"plateforme":"windows"' "$l"
r=$(sh "$C" play bnet-osi --json 2>/dev/null); rc=$?
verif "play debranche : code 8" 8 "$rc"
contient "play debranche : evenement" '"code":"hors_ligne"' "$r"
contient "play debranche : le disque" "SSK" "$r"

echo "== sauvegardes dans le prefixe Battle.net"
s=$(WINEPREFIX="$T/autre-prefixe" sh "$R/tests/sync_saves_steam.sh" bnet-osi etat)
contient "saves : ligne livree" '"configure":true' "$s"
contient "saves : un fichier dans le prefixe Battle.net" '"local":{"fichiers":1' "$s"
WINEPREFIX="$T/autre-prefixe" sh "$R/tests/sync_saves_steam.sh" bnet-osi backup >/dev/null 2>&1
[ -f "$T/copies/bnet-osi/Lucas.d2s" ] && ok "saves : copie faite" || echec "saves : copie absente ($(find "$T/copies" -type f | head -3))"

echo "== installer : faux Wine, faux installeur (rien n'est lance)"
FW="$T/faux-wine"; mkdir -p "$FW/bin"
# wineboot cree un prefixe minimal ; wine (reg import) et wineserver ne font rien
printf '#!/bin/sh\nmkdir -p "$WINEPREFIX/drive_c/windows/system32" "$WINEPREFIX/drive_c/users/joueur/AppData/Roaming/Battle.net" && echo "WINE REGISTRY Version 2" >"$WINEPREFIX/system.reg"\n' >"$FW/bin/wineboot"
printf '#!/bin/sh\nexit 0\n' >"$FW/bin/wineserver"
# (printf et non echo : le echo de sh lit « \c » de C:\cidre comme une fin de sortie)
cat >"$FW/bin/wine" <<'FIN'
#!/bin/sh
printf '%s\n' "$*" >>"$WINEPREFIX/faux-wine.txt"
FIN
chmod +x "$FW/bin/"*
# l'installeur : il « installe » le client une seconde apres son lancement
cat >"$T/etape2-installeur.sh" <<'FIN'
#!/bin/sh
printf '%s|' "$@" >>"$CIDRE_ESSAI/args-installeur"; echo >>"$CIDRE_ESSAI/args-installeur"
sleep 1
mkdir -p "$WINEPREFIX/drive_c/Program Files (x86)/Battle.net" && printf 'MZ' >"$WINEPREFIX/drive_c/Program Files (x86)/Battle.net/Battle.net.exe"
FIN
{ printf 'MZ'; dd if=/dev/zero bs=1024 count=1100 2>/dev/null; printf 'Blizzard Entertainment, Inc.'; } >"$T/Battle.net-Setup.exe"
printf 'MZ pas Blizzard' >"$T/faux-setup.exe"
PN="$T/pfx-neuf"
export CIDRE_ESSAI="$T"
r=$(CIDRE_BNET_PREFIXE="$PN" CIDRE_BNET_INSTALLEUR="$T/faux-setup.exe" sh "$B" installer --json 2>/dev/null); rc=$?
verif "installeur invalide : code 1" 1 "$rc"
contient "installeur invalide : evenement" '"code":"installeur_invalide"' "$r"
[ ! -e "$PN" ] && ok "installeur invalide : aucun prefixe cree" || echec "installeur invalide : prefixe cree pour rien"
r=$(CIDRE_BNET_PREFIXE="$PN" CIDRE_BNET_INSTALLEUR="$T/Battle.net-Setup.exe" CIDRE_BNET_WINE="$FW" CIDRE_BNET_ETAPE2="$T/etape2-installeur.sh" \
     CIDRE_LANGUE_MAC=fr-FR sh "$B" installer --json 2>"$T/installer.err"); rc=$?
verif "installer : code 0" 0 "$rc"
verif "installer : etapes dans l'ordre" "telechargement prefixe installeur client" "$(printf '%s\n' "$r" | sed -n 's/.*"etape":"\([a-z]*\)".*/\1/p' | paste -sd ' ' -)"
contient "installer : installe" '"evenement":"installe","deja":false' "$r"
[ -f "$PN/drive_c/windows/system32/../../../system.reg" ] && ok "installer : prefixe cree" || echec "installer : pas de prefixe"
contient "installer : runtime Visual C++ declare" "reg import C:" "$(cat "$PN/faux-wine.txt" 2>/dev/null)"
contient "installer : son fichier .reg" "cidre-vcruntime.reg" "$(cat "$PN/faux-wine.txt" 2>/dev/null)"
verif "installer : arguments de l'installeur" "Z:$(printf '%s' "$T" | tr '/' '\\')\\Battle.net-Setup.exe|--lang=frFR|--installpath=C:\\Program Files (x86)\\Battle.net|" "$(head -1 "$T/args-installeur")"
verif "installer : marque" "pour=client" "$(cat "$PN/.cidre-client")"
r=$(CIDRE_BNET_PREFIXE="$PN" sh "$B" installer --json 2>/dev/null)
contient "installer : deja installe" '"evenement":"installe","deja":true' "$r"
r=$(CIDRE_BNET_PREFIXE="$PN" sh "$R/cidre" battlenet installer 2>&1)
contient "cidre battlenet installer : deja installe" "deja installe" "$r"
r=$(CIDRE_BNET_PREFIXE="$T/sans-client" sh "$R/cidre" battlenet ouvrir --json 2>/dev/null); rc=$?
verif "ouvrir --json sans client : code 5" 5 "$rc"
contient "ouvrir --json sans client : evenement" '"evenement":"erreur","code":"absent"' "$r"
verif "locale : fr-FR" frFR "$(CIDRE_LANGUE_MAC=fr-FR sh "$B" locale)"
verif "locale : en-GB" enGB "$(CIDRE_LANGUE_MAC=en-GB sh "$B" locale)"
verif "locale : pt-PT -> ptBR" ptBR "$(CIDRE_LANGUE_MAC=pt-PT sh "$B" locale)"
verif "locale : zh-Hant-TW" zhTW "$(CIDRE_LANGUE_MAC=zh-Hant-TW sh "$B" locale)"
verif "locale : inconnue -> enUS" enUS "$(CIDRE_LANGUE_MAC=xx-XX sh "$B" locale)"
r=$(CIDRE_BNET_PREFIXE="$T/hors-ligne" CIDRE_BNET_INSTALLEUR_URL="http://127.0.0.1:9/rien" sh "$B" installer --json 2>/dev/null); rc=$?
verif "hors ligne : code 1" 1 "$rc"
contient "hors ligne : evenement" '"code":"telechargement"' "$r"

echo "== lanceur : options FEX de la fiche pour le seul exe du jeu (AppConfig)"
FB=$(awk '/^# --- fex du jeu battle.net : debut ---/,/^# --- fex du jeu battle.net : fin ---/' "$R/tests/lancer_depuis_steam.sh")
# (FEX_DISQUE_JEU : pose plus haut par les reglages FEX ; f5f0b1f)
FB="FEX_DISQUE_JEU=\${FEX_DISQUE_JEU:-non}
$FB"
[ -n "$FB" ] && ok "bloc trouve dans lancer_depuis_steam.sh" || echec "bloc absent de lancer_depuis_steam.sh"
fex_bnet() { # <BNET> <MAXINST> <MULTIBLOCK> : env apres le bloc, une variable par ligne
   ( WINEPREFIX="$T/pfx-fex" JOURNAL="$T/fex.log" PROG="Diablo IV.exe" BNET=$1
     unset FEX_MAXINST FEX_MULTIBLOCK FEX_APP_CONFIG_LOCATION
     [ -z "$2" ] || export FEX_MAXINST=$2; [ -z "$3" ] || export FEX_MULTIBLOCK=$3
     mkdir -p "$WINEPREFIX"; eval "$FB"
     printf 'MAXINST=%s\nMULTIBLOCK=%s\nLOC=%s\n' "${FEX_MAXINST:-}" "${FEX_MULTIBLOCK:-}" "${FEX_APP_CONFIG_LOCATION:-}" )
}
e=$(fex_bnet oui 500 0)
contient "battle.net : FEX_MAXINST retire de l'environnement" "MAXINST=
MULTIBLOCK=
" "$e"
verif "battle.net : AppConfig du jeu" '{"Config":{"MaxInst":"500","Multiblock":"0"}}' "$(cat "$T/pfx-fex/.cidre-fex/AppConfig/Diablo IV.exe.json" 2>/dev/null)"
verif "battle.net : FEX_APP_CONFIG_LOCATION en chemin Windows" "LOC=Z:$(printf '%s' "$T/pfx-fex/.cidre-fex/" | tr '/' '\\')" "$(printf '%s\n' "$e" | grep '^LOC=')"
contient "battle.net : dit au journal" "pour Diablo IV.exe seul" "$(cat "$T/fex.log")"
rm -rf "$T/pfx-fex"
fex_bnet oui 500 "" >/dev/null
verif "battle.net : MaxInst seul" '{"Config":{"MaxInst":"500"}}' "$(cat "$T/pfx-fex/.cidre-fex/AppConfig/Diablo IV.exe.json" 2>/dev/null)"
rm -rf "$T/pfx-fex"
e=$(fex_bnet non 500 0)
contient "Steam : l'environnement garde FEX_MAXINST" "MAXINST=500
MULTIBLOCK=0
LOC=" "$e"
[ ! -e "$T/pfx-fex/.cidre-fex" ] && ok "Steam : pas d'AppConfig" || echec "Steam : AppConfig ecrit"
rm -rf "$T/pfx-fex"
verif "battle.net sans option : rien" "LOC=" "$(fex_bnet oui "" "" | grep '^LOC=')"

echo "== ilot : fiche, environnement, runtime, prefixe aligne (sans Wine)"
IL="$R/tests/ilot.sh"
verif "fiche bnet-osi : ilot" true "$(sh "$R/tests/profil_cidre.sh" bnet-osi 2>/dev/null | sed -n 's/^ilot=//p' | head -1)"
verif "fiche bnet-fen : ilot" true "$(sh "$R/tests/profil_cidre.sh" bnet-fen 2>/dev/null | sed -n 's/^ilot=//p' | head -1)"
verif "defaut : pas d'ilot" false "$(sh "$R/tests/profil_cidre.sh" bnet-truc 2>/dev/null | sed -n 's/^ilot=//p' | head -1)"
e=$(sh "$IL" env "Diablo IV.exe")
contient "env : exe avec espace" "export CIDRE_ILOT_EXE='Diablo IV.exe'" "$e"
contient "env : un seul processus" "export CIDRE_ILOT_UNIQUE='1'" "$e"
contient "env : jumelles armees" "export CIDRE_SMC_ARME='1'" "$e"
contient "env : vues partagees en copie" "export CIDRE_ILOT_VUES_PARTAGEES='copie'" "$e"
absent "env : pas de chronologie en production" "CIDRE_ILOT_CHRONO" "$e"
contient "env : appels entre processus (parties D4)" "export CIDRE_ILOT_XPROC='1'" "$e"
contient "env : pages validees rearmees (0360)" "export CIDRE_SMC_REARMER='1'" "$e"
contient "env : extensions FEX des parties D4" "export FEX_HOSTFEATURES='enablecrypto'" "$e"
contient "env : valeur de l'environnement gardee" "export CIDRE_SMC_REARMER='0'" "$(CIDRE_SMC_REARMER=0 sh "$IL" env D2R.exe)"
absent "env : pas de fils bloques en production" "CIDRE_ILOT_BLOQUES" "$e"
contient "env : chronologie au journal detaille" "CIDRE_ILOT_CHRONO='1'" "$(CIDRE_ILOT_JOURNAL=1 sh "$IL" env D2R.exe)"
sh "$IL" env "a'b" >/dev/null 2>&1; verif "env : nom avec apostrophe refuse" 2 "$?"
# runtimes factices : celui de Cidre et un runtime de dev de l'ilot ; chargeurs Mach-O (copies de /bin/echo)
FR="$T/rel"; FD="$T/dev-ilot"
for d in "$FR" "$FD"; do
   mkdir -p "$d/bin" "$d/lib/wine/aarch64-unix" "$d/lib/wine/aarch64-windows"
   cp /bin/echo "$d/bin/wine"; cp /bin/echo "$d/lib/wine/aarch64-unix/wine"
done
# (serie D4 : le runtime de Cidre porte l'ilot dans ntdll.so, win32u.so et xtajit64.dll ; les artefacts de l'ilot
# sont les cinq DLL PE sans ldp q)
PE5="ntdll.dll kernelbase.dll kernel32.dll ucrtbase.dll msvcrt.dll"
printf 'ntdll de cidre garde controlee' >"$FR/lib/wine/aarch64-unix/ntdll.so"; printf 'win32u de cidre' >"$FR/lib/wine/aarch64-unix/win32u.so"
printf 'winemac' >"$FR/lib/wine/aarch64-unix/winemac.so"
for f in $PE5 xtajit64.dll xtajit.dll user32.dll; do printf "$f de cidre" >"$FR/lib/wine/aarch64-windows/$f"; done
for f in $PE5; do printf "$f de l'ilot" >"$FD/lib/wine/aarch64-windows/$f"; done
export CIDRE_ILOT_REL="$FR" CIDRE_ILOT_SOURCE="$T/ilot-src" CIDRE_ILOT_RUNTIME="$T/cidre/ilot/wine11-arm64"
r=$(sh "$IL" disponible); verif "disponible : runtime absent" "non : runtime de l'ilot absent ($CIDRE_ILOT_RUNTIME)" "$r"
r=$(sh "$IL" preparer 2>&1); verif "preparer : sans artefacts, code 3" "ilot : artefacts absents ($T/ilot-src)" "$r"
mkdir -p "$T/rel-sans/lib/wine/aarch64-unix"; printf 'pas de garde' >"$T/rel-sans/lib/wine/aarch64-unix/ntdll.so"
CIDRE_ILOT_REL="$T/rel-sans" sh "$IL" importer "$FD" >/dev/null 2>&1; verif "importer : runtime de Cidre sans l'ilot refuse" 2 "$?"
sh "$IL" importer "$FD" >/dev/null 2>&1; verif "importer : manifeste" 5 "$(wc -l <"$T/ilot-src/ilot.manifeste" | tr -d ' ')"
r=$(sh "$IL" preparer 2>&1); contient "preparer : runtime fait" "runtime prepare" "$r"
verif "runtime : ntdll.so de Cidre (ilot dans la serie)" "ntdll de cidre garde controlee" "$(cat "$CIDRE_ILOT_RUNTIME/lib/wine/aarch64-unix/ntdll.so")"
verif "runtime : DLL PE de l'ilot" "ntdll.dll de l'ilot msvcrt.dll de l'ilot" "$(cat "$CIDRE_ILOT_RUNTIME/lib/wine/aarch64-windows/ntdll.dll") $(cat "$CIDRE_ILOT_RUNTIME/lib/wine/aarch64-windows/msvcrt.dll")"
verif "runtime : le reste vient de Cidre" "winemac user32.dll de cidre" "$(cat "$CIDRE_ILOT_RUNTIME/lib/wine/aarch64-unix/winemac.so") $(cat "$CIDRE_ILOT_RUNTIME/lib/wine/aarch64-windows/user32.dll")"
codesign -d --entitlements - "$CIDRE_ILOT_RUNTIME/lib/wine/aarch64-unix/wine" 2>/dev/null | grep -q com.apple.security.hypervisor \
   && ok "runtime : chargeur signe avec le droit hyperviseur" || echec "runtime : chargeur sans le droit hyperviseur"
codesign -d --entitlements - "$FR/lib/wine/aarch64-unix/wine" 2>/dev/null | grep -q com.apple.security.hypervisor \
   && echec "runtime de Cidre re-signe (il ne doit pas etre touche)" || ok "runtime de Cidre intact"
verif "preparer : deja a jour" "ilot : runtime a jour ($CIDRE_ILOT_RUNTIME)" "$(sh "$IL" preparer 2>&1)"
if [ "$(sysctl -n kern.hv_support 2>/dev/null)" = 1 ]; then verif "disponible : oui" oui "$(sh "$IL" disponible)"
else contient "disponible : sans hyperviseur" "hyperviseur indisponible" "$(sh "$IL" disponible)"; fi
printf 'ntdll de cidre garde controlee, mise a jour' >"$FR/lib/wine/aarch64-unix/ntdll.so"
contient "runtime de Cidre change : perime" "perime" "$(sh "$IL" disponible)"
contient "runtime de Cidre change : refait" "runtime prepare" "$(sh "$IL" preparer 2>&1)"
verif "runtime refait : ntdll.so de Cidre mis a jour" "ntdll de cidre garde controlee, mise a jour" "$(cat "$CIDRE_ILOT_RUNTIME/lib/wine/aarch64-unix/ntdll.so")"
verif "runtime refait : ntdll.dll de l'ilot" "ntdll.dll de l'ilot" "$(cat "$CIDRE_ILOT_RUNTIME/lib/wine/aarch64-windows/ntdll.dll")"
# prefixe aligne : DLL lues sur le disque, d'un runtime a l'autre (xtajit.dll, FEX du client 32 bits, jamais)
AP="$T/pfx-aligne"; mkdir -p "$AP/drive_c/windows/system32"
for f in $PE5 xtajit64.dll xtajit.dll; do cp "$FR/lib/wine/aarch64-windows/$f" "$AP/drive_c/windows/system32/"; done
r=$(sh "$IL" aligner "$AP" ilot); contient "aligner ilot : dit" "5 DLL" "$r"
verif "aligner ilot : xtajit.dll du client intact" "xtajit.dll de cidre" "$(cat "$AP/drive_c/windows/system32/xtajit.dll")"
verif "aligner ilot : ntdll.dll de l'ilot" "ntdll.dll de l'ilot" "$(cat "$AP/drive_c/windows/system32/ntdll.dll")"
verif "aligner ilot : marque" ilot "$(cat "$AP/.cidre-ilot-alignement")"
verif "aligner ilot : relance sans rien" "" "$(sh "$IL" aligner "$AP" ilot)"
sh "$IL" aligner "$AP" normal >/dev/null
verif "aligner normal : retour au runtime de Cidre" "ntdll.dll de cidre kernelbase.dll de cidre" "$(cat "$AP/drive_c/windows/system32/ntdll.dll") $(cat "$AP/drive_c/windows/system32/kernelbase.dll")"
sh "$IL" aligner "$AP" autre >/dev/null 2>&1; verif "aligner : mode inconnu" 2 "$?"
# lanceur : bloc de l'ilot (choix du runtime et de l'environnement)
IB=$(awk '/^# --- ilot : debut ---/,/^# --- ilot : fin ---/' "$R/tests/lancer_depuis_steam.sh")
[ -n "$IB" ] && ok "bloc ilot trouve dans lancer_depuis_steam.sh" || echec "bloc ilot absent de lancer_depuis_steam.sh"
ilot_bloc() { # <BNET> <ilot de la fiche> [runtime de l'ilot] : env apres le bloc
   ( JOURNAL="$T/ilot.log" PROG="Diablo IV.exe" BNET=$1 V=$2; : >"$JOURNAL"
     [ -z "${3:-}" ] || export CIDRE_ILOT_RUNTIME=$3 CIDRE_ILOT_SOURCE=$3-artefacts   # (ni runtime ni artefacts)
     opt() { case $1 in ilot) echo "$V" ;; *) echo false ;; esac; }
     unset WINE CIDRE_BNET_WINE WINE_ARM64 CIDRE_ILOT CIDRE_ILOT_EXE CIDRE_ILOT_ALIGNEMENT CIDRE_TSO; export FEX_TSOENABLED=1
     eval "$IB"
     printf 'JEU=%s\nWINE=%s\nBNETW=%s\nARM64=%s\nEXE=%s\nALIGN=%s\nTSO=%s\n' "$ILOT_JEU" "${WINE:-}" "${CIDRE_BNET_WINE:-}" "${WINE_ARM64:-}" \
        "${CIDRE_ILOT_EXE:-}" "${CIDRE_ILOT_ALIGNEMENT:-}" "${FEX_TSOENABLED:-}" )
}
if [ "$(sysctl -n kern.hv_support 2>/dev/null)" = 1 ]; then
   e=$(ilot_bloc oui true)
   contient "lanceur : jeu dans l'ilot" "JEU=oui" "$e"
   # FEX sans 0497 : 0288/0289 (garde-fous de FEX dans l'ilot) ne lisent que FEX_TSOENABLED=0 de l'environnement
   contient "lanceur : FEX sans 0497, FEX_TSOENABLED=0 dans l'ilot (0288/0289)" "TSO=0" "$e"
   contient "lanceur : FEX sans 0497 dit au journal" "FEX sans 0497" "$(cat "$T/ilot.log")"
   # FEX 0497 : 0288/0289 suivent le TSO effectif (AppConfig du jeu) ; le client Battle.net garde son TSO logiciel
   XJ="$CIDRE_ILOT_RUNTIME/lib/wine/aarch64-windows/xtajit64.dll"; cp "$XJ" "$T/xtajit64.sauve"
   printf 'ilot : TSO logiciel {} (configuration effective), ldp q {}' >>"$XJ"
   e97=$(ilot_bloc oui true)
   cp "$T/xtajit64.sauve" "$XJ"
   contient "lanceur : FEX 0497, FEX_TSOENABLED retire (client Battle.net avec TSO)" "TSO=
" "$e97
"
   contient "lanceur : FEX 0497, toujours dans l'ilot" "JEU=oui" "$e97"
   contient "lanceur : client par le runtime de l'ilot" "WINE=$CIDRE_ILOT_RUNTIME/bin/wine" "$e"
   contient "lanceur : wineserver et FEX du runtime de l'ilot" "BNETW=$CIDRE_ILOT_RUNTIME
ARM64=$CIDRE_ILOT_RUNTIME" "$e"
   contient "lanceur : exe du jeu" "EXE=Diablo IV.exe" "$e"
   contient "lanceur : prefixe a aligner sur l'ilot" "ALIGN=ilot" "$e"
   contient "lanceur : dit au journal" "dans l'ilot" "$(cat "$T/ilot.log")"
fi
e=$(ilot_bloc oui true "$T/nulle-part")
contient "lanceur : ilot indisponible, hors ilot" "JEU=non
WINE=
" "$e"
contient "lanceur : indisponible, prefixe remis au runtime de Cidre" "ALIGN=normal" "$e"
contient "lanceur : hors ilot, TSO logiciel garde" "TSO=1" "$e"
contient "lanceur : indisponible dit au journal" "indisponible" "$(cat "$T/ilot.log")"
verif "lanceur : fiche sans ilot" "JEU=non ALIGN=normal" "$(ilot_bloc oui false | grep -E '^(JEU|ALIGN)=' | paste -sd ' ' -)"
verif "lanceur : Steam, pas d'ilot ni d'alignement" "JEU=non ALIGN=" "$(ilot_bloc non true | grep -E '^(JEU|ALIGN)=' | paste -sd ' ' -)"
# AppConfig : TSO logiciel coupe pour le seul exe du jeu dans l'ilot
( WINEPREFIX="$T/pfx-tso" JOURNAL="$T/fex.log" PROG="Diablo IV.exe" BNET=oui ILOT_JEU=oui
  unset FEX_MAXINST FEX_MULTIBLOCK; export FEX_MAXINST=500; mkdir -p "$WINEPREFIX"; eval "$FB" )
verif "AppConfig : TSO coupe dans l'ilot" '{"Config":{"MaxInst":"500","TSOEnabled":"0"}}' "$(cat "$T/pfx-tso/.cidre-fex/AppConfig/Diablo IV.exe.json" 2>/dev/null)"
( WINEPREFIX="$T/pfx-tso2" JOURNAL="$T/fex.log" PROG="D2R.exe" BNET=oui ILOT_JEU=oui
  unset FEX_MAXINST FEX_MULTIBLOCK; mkdir -p "$WINEPREFIX"; eval "$FB" )
verif "AppConfig : TSO seul" '{"Config":{"TSOEnabled":"0"}}' "$(cat "$T/pfx-tso2/.cidre-fex/AppConfig/D2R.exe.json" 2>/dev/null)"
grep -q 'aligner_ilot "${CIDRE_ILOT_ALIGNEMENT:-normal}"' "$B" && ok "battlenet jouer : prefixe aligne" || echec "battlenet jouer : pas d'alignement"
grep -q 'aligner_ilot "${CIDRE_ILOT_ALIGNEMENT:-normal}" >&2' "$B" && ok "battlenet ouvrir : prefixe remis au runtime de Cidre (sauf essai dans l'ilot)" || echec "battlenet ouvrir : pas d'alignement"
verif "ilot.sh : enveloppe" "}" "$(tail -1 "$IL")"
# multibloc : celui de FEX dans l'ilot (fex_multiblock = false de la fiche ne vaut que hors ilot)
if [ "$(sysctl -n kern.hv_support 2>/dev/null)" = 1 ]; then
   e=$( ( JOURNAL="$T/ilot.log" PROG="D2R.exe" BNET=oui; opt() { case $1 in (ilot) echo true ;; (*) echo false ;; esac; }
          export FEX_MULTIBLOCK=0; unset CIDRE_FEX_MULTIBLOCK; eval "$IB"; printf 'MB=%s' "${FEX_MULTIBLOCK:-}" ) )
   verif "lanceur : multibloc de FEX dans l'ilot" "MB=" "$e"
   e=$( ( JOURNAL="$T/ilot.log" PROG="D2R.exe" BNET=oui; opt() { case $1 in (ilot) echo true ;; (*) echo false ;; esac; }
          export FEX_MULTIBLOCK=0 CIDRE_FEX_MULTIBLOCK=0; eval "$IB"; printf 'MB=%s' "${FEX_MULTIBLOCK:-}" ) )
   verif "lanceur : CIDRE_FEX_MULTIBLOCK explicite garde la main" "MB=0" "$e"
fi
# AppConfig d'un lancement dans l'ilot, puis lancement sans option FEX : retire
mkdir -p "$T/pfx-tso3/.cidre-fex/AppConfig"; printf '{"Config":{"TSOEnabled":"0"}}\n' >"$T/pfx-tso3/.cidre-fex/AppConfig/D2R.exe.json"
( WINEPREFIX="$T/pfx-tso3" JOURNAL="$T/fex.log" PROG="D2R.exe" BNET=oui ILOT_JEU=non; unset FEX_MAXINST FEX_MULTIBLOCK; eval "$FB" )
[ ! -e "$T/pfx-tso3/.cidre-fex/AppConfig/D2R.exe.json" ] && ok "AppConfig perime (TSO coupe) retire hors ilot" || echec "AppConfig perime reste"
echo "== lanceur : pile Diablo IV (KosmicKrisp 0430-0494, FEX 0366-0493 ; INTEGRATION_D4.md)"
KB=$(awk '/^# --- pile kk d4 : debut ---/,/^# --- pile kk d4 : fin ---/' "$R/tests/lancer_depuis_steam.sh")
[ -n "$KB" ] && ok "bloc pile kk d4 trouve" || echec "bloc pile kk d4 absent de lancer_depuis_steam.sh"
CDB=$(awk '/^# compile_differee = <n>/,/^esac$/' "$R/tests/lancer_depuis_steam.sh")
[ -n "$CDB" ] && ok "cas compile_differee trouve" || echec "cas compile_differee absent de lancer_depuis_steam.sh"
KB="$CDB
$KB"
XB=$(awk '/^# --- reglages FEX : debut ---/,/^# --- reglages FEX : fin ---/' "$R/tests/lancer_depuis_steam.sh")
KD=$(awk '/^kk_defaut\(\) \{/,/^}/' "$R/tests/lancer_depuis_steam.sh")
# pile_d4 <bloc> <fiche : cle=valeur ...> : variables CIDRE_* posees par le bloc, triees, sur une ligne
pile_d4() {
   ( B=$1; shift; FICHE="$*"
     for v in $(env | sed -n 's/^\(CIDRE_[A-Z0-9_]*\)=.*/\1/p'); do case " ${GARDER:-} " in *" $v "*) ;; *) unset "$v" ;; esac; done
     unset MESA_KK_PIPELINE_CACHE FEX_DISKCACHE FEX_X87REDUCEDPRECISION FEX_MAXINST FEX_MULTIBLOCK
     MESA_KK_PIPELINE_CACHE="$T/kkcache"; DOSSIER="$T"; PROG="x.exe"; JOURNAL="$T/d4.log"; KK_OPTIONS=; BNET=${BNET:-non}
     profil() { for kv in $FICHE; do [ "${kv%%=*}" = "$1" ] && { printf '%s\n' "${kv#*=}" | tr '+' ' '; return; }; done; echo ""; }
     opt() { eval "v=\${$2:-}"; case $v in 1) echo true; return ;; 0) echo false; return ;; '') ;; *) echo "$v"; return ;; esac; profil "$1"; }
     est_pe32() { return 1; }
     eval "$KD"; eval "$B"
     if [ -n "${MOTIF:-}" ]; then env | grep -E "$MOTIF" | LC_ALL=C sort | tr '\n' ' '
     else env | grep -E '^CIDRE_' | grep -v -e '^CIDRE_HAUT_NUL=' -e '^CIDRE_SONNETTE_RETOUR=' | LC_ALL=C sort | tr '\n' ' '; fi )
}
e=$(pile_d4 "$KB" compilation_kk=cache_disque+frontal_differe+pipeline_paresseux+fond+base_pipelines+cache_fonctions+variantes attente_present=gpu nan_strict=true compile_differee=8)
verif "kk d4 : reglage de la fiche bnet-fen" "CIDRE_BASE_PIPELINES=$T/kkcache/base-pipelines CIDRE_CACHE_DISQUE=1 CIDRE_CACHE_FONCTIONS=1 CIDRE_COMPILE_DIFFEREE=8 CIDRE_COMPILE_FOND=4 CIDRE_FRONTAL_DIFFERE=1 CIDRE_NAN_STRICT=1 CIDRE_PIPELINE_PARESSEUX=1 CIDRE_WSI_ATTENTE_PRESENT=gpu " "$e"
verif "kk d4 : relus_legers = true pose CIDRE_RELUS_LEGERS=1 (0501)" "CIDRE_RELUS_LEGERS=1 CIDRE_VARIANTES=0 " "$(pile_d4 "$KB" relus_legers=true)"
verif "kk d4 : CIDRE_NAN_STRICT=0 coupe nan_strict de la fiche (0495)" "CIDRE_VARIANTES=0 " "$(export CIDRE_NAN_STRICT=0; GARDER=CIDRE_NAN_STRICT pile_d4 "$KB" nan_strict=true)"
[ -d "$T/kkcache/base-pipelines" ] && ok "kk d4 : dossier de la base cree" || echec "kk d4 : dossier de la base absent"
verif "kk d4 : fiche sans option : variantes coupees, rien d'autre" "CIDRE_VARIANTES=0 " "$(pile_d4 "$KB")"
verif "kk d4 : compile_differee = true" "CIDRE_COMPILE_DIFFEREE=1 CIDRE_VARIANTES=0 " "$(pile_d4 "$KB" compile_differee=true)"
verif "kk d4 : cadence et sans_attente" "CIDRE_PIPELINE_SANS_ATTENTE=1 CIDRE_VARIANTES=0 CIDRE_WSI_CADENCE=30 " "$(pile_d4 "$KB" compilation_kk=sans_attente cadence=30)"
verif "kk d4 : CIDRE_COMPILE_FOND=0 retire le fond de la fiche" "CIDRE_CACHE_DISQUE=1 CIDRE_VARIANTES=0 " \
   "$(export CIDRE_COMPILE_FOND=0; GARDER=CIDRE_COMPILE_FOND pile_d4 "$KB" compilation_kk=cache_disque+fond)"
verif "kk d4 : CIDRE_VARIANTES explicite garde la main" "CIDRE_VARIANTES=/tmp/v.bin " "$(export CIDRE_VARIANTES=/tmp/v.bin; GARDER=CIDRE_VARIANTES pile_d4 "$KB")"
e=$(pile_d4 "$XB" fex_disque=true fex_smc_chaud=64)
verif "fex d4 : cache disque de Cidre et SMC chaud" "CIDRE_ARME_RAPIDE=0 CIDRE_FEX_DISQUE=1 CIDRE_FEX_DISQUE_CLE_BRUTE=0 CIDRE_FEX_DISQUE_MAX_MO=0 CIDRE_FEX_DISQUE_MO=256 CIDRE_FEX_DISQUE_VALIDES=1 CIDRE_SMC_EN_LIGNE_CHAUD=64 " "$e"
verif "fex d4 : rien par defaut" "" "$(pile_d4 "$XB")"
# jeu Battle.net : cache par l'AppConfig du seul exe (f5f0b1f), pas par CIDRE_FEX_DISQUE
verif "fex d4 battle.net : cache par l'AppConfig, pas par CIDRE_FEX_DISQUE" "CIDRE_ARME_RAPIDE=0 CIDRE_FEX_DISQUE_CLE_BRUTE=0 CIDRE_FEX_DISQUE_MAX_MO=0 CIDRE_FEX_DISQUE_MO=256 CIDRE_FEX_DISQUE_VALIDES=1 CIDRE_SMC_EN_LIGNE_CHAUD=64 " "$(BNET=oui pile_d4 "$XB" fex_disque=true fex_smc_chaud=64)"
# pile FEX de D4 : ni haut nul ni sonnette de retour (parties de dev ; ils entrent dans le seau du cache disque)
verif "fex d4 : sans CIDRE_HAUT_NUL ni CIDRE_SONNETTE_RETOUR" "" "$(MOTIF='^CIDRE_(HAUT_NUL|SONNETTE_RETOUR)=' pile_d4 "$XB" fex_disque=true)"
verif "fex : haut nul et sonnette de retour hors pile D4" "CIDRE_HAUT_NUL=2 CIDRE_SONNETTE_RETOUR=1 " "$(MOTIF='^CIDRE_(HAUT_NUL|SONNETTE_RETOUR)=' pile_d4 "$XB")"
verif "fex d4 : CIDRE_HAUT_NUL explicite garde la main" "CIDRE_HAUT_NUL=1 " "$(export CIDRE_HAUT_NUL=1; GARDER=CIDRE_HAUT_NUL MOTIF='^CIDRE_(HAUT_NUL|SONNETTE_RETOUR)=' pile_d4 "$XB" fex_disque=true)"
verif "fex d4 : CIDRE_FEX_DISQUE=0 coupe la fiche" "" "$(export CIDRE_FEX_DISQUE=0; GARDER=CIDRE_FEX_DISQUE pile_d4 "$XB" fex_disque=true)"
F4=$(sh "$R/tests/profil_cidre.sh" bnet-fen 2>/dev/null)
verif "fiche bnet-fen : compilation_kk" 'cache_disque frontal_differe pipeline_paresseux fond base_pipelines cache_fonctions variantes' "$(printf '%s\n' "$F4" | sed -n 's/^compilation_kk=//p' | head -1)"
verif "fiche bnet-fen : fex_disque, fex_smc_chaud, compile_differee" "true 64 8" "$(printf '%s\n' "$F4" | sed -n 's/^fex_disque=//p' | head -1) $(printf '%s\n' "$F4" | sed -n 's/^fex_smc_chaud=//p' | head -1) $(printf '%s\n' "$F4" | sed -n 's/^compile_differee=//p' | head -1)"
verif "fiche bnet-fen : nan_strict (0495)" "true" "$(printf '%s\n' "$F4" | sed -n 's/^nan_strict=//p' | head -1)"
verif "fiche bnet-fen : relus_legers (0501)" "true" "$(printf '%s\n' "$F4" | sed -n 's/^relus_legers=//p' | head -1)"

# connexion demandee par le client (journal du client depuis le debut du lancement)
LG="$P/drive_c/users/joueur/AppData/Local/Battle.net/Logs"; mkdir -p "$LG"
printf 'I 2026-10-25 00:40:25 [LoginController] Tassadar token rejected by BGS: web_auth_url\nE 2026-10-25 [BNLogin] Login failed. error=ERROR_TOKEN_NOT_FOUND (49)\n' >"$LG/battle.net-20261025T004011.log"
verif "connexion demandee : journal du client" oui "$(sh "$B" connexion $(( $(date +%s) - 60 )))"
verif "connexion demandee : journal plus ancien que le lancement" non "$(sh "$B" connexion $(( $(date +%s) + 60 )))"
rm -rf "$LG"
EJ="$T/expl.log"; printf '=== 2026-10-25 02:40:00  appid=?  jeu=D2R.exe\n    battlenet : connexion demandee : le client attend tes identifiants\nwineboot failed\n' >"$EJ"
contient "expliquer : connexion Battle.net" "attend que tu te connectes" "$(SteamAppId= sh "$R/tests/expliquer_sortie.sh" 7 "$EJ" 2>&1)"
printf '=== 2026-10-25 02:40:00  appid=?  jeu=D2R.exe\n    battlenet : D2R.exe pas vu apres 900 s (connexion faite ?)\neglCreateWindowSurface failed\nwineboot\n' >"$EJ"
r=$(SteamAppId= sh "$R/tests/expliquer_sortie.sh" 1 "$EJ" 2>&1)
contient "expliquer : jeu jamais lance par le client" "n'a pas lance le jeu" "$r"
absent "expliquer : pas de prefixe abime pour Battle.net" "prefixe Wine" "$r"
unset CIDRE_ILOT_REL CIDRE_ILOT_SOURCE CIDRE_ILOT_RUNTIME

echo "== livraison"
grep -q 'battlenet.sh' "$R/tests/empaqueter_runtime.sh" && ok "empaqueter : battlenet.sh" || echec "empaqueter : battlenet.sh absent"
grep -q 'battlenet.conf' "$R/tests/empaqueter_runtime.sh" && ok "empaqueter : battlenet.conf" || echec "empaqueter : battlenet.conf absent"
grep -q 'vcruntime_registre.sh' "$R/tests/empaqueter_runtime.sh" && ok "empaqueter : vcruntime_registre.sh" || echec "empaqueter : vcruntime_registre.sh absent"
grep -q 'ilot.sh' "$R/tests/empaqueter_runtime.sh" && ok "empaqueter : ilot.sh" || echec "empaqueter : ilot.sh absent"
grep -q 'outils/hyperviseur.plist' "$R/tests/empaqueter_runtime.sh" && ok "empaqueter : hyperviseur.plist" || echec "empaqueter : hyperviseur.plist absent"
verif "enveloppe : derniere ligne" "}" "$(tail -1 "$B")"

echo "$nb verifications, $ko echec(s)"
[ $ko -eq 0 ]
