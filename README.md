# EasyIP Mac — Pan-Optes

App macOS qui retrouve les caméras PTZ Panasonic **AW-HE / AW-UE** sur le réseau, y compris celles qui ne sont pas dans le même sous-réseau que le Mac, et leur attribue une adresse IP compatible.

- Mac Apple Silicon et Intel (binaire universel), macOS 12 ou plus récent.
- Interface en français et en anglais, en mode clair ou sombre, aux couleurs de Pan-Optes.
- **Télécharger :** dernière version dans l'onglet [Releases](../../releases/latest).

> Outil indépendant développé par l'association Pan-Optes, ni affilié à Panasonic, ni approuvé par Panasonic. Panasonic, AW-HE et AW-UE sont des marques de Panasonic Holdings Corporation.

## Construire l'app et le DMG

```bash
bash build.sh
```

Le script lance les tests, compile l'app universelle, ajoute l'icône et les logos, signe l'app, exécute l'auto-test puis crée `dist/EasyIPMac-<version>.dmg`. Avec `--no-dmg`, il produit seulement `dist/EasyIP Mac.app`.

Xcode doit être installé. Le script l'utilise automatiquement, même si le Terminal est réglé sur les « Command Line Tools ».

Pour changer de version, modifiez le fichier `VERSION`.

### Signature Apple (facultatif)

Sans compte Apple Developer, l'app est signée localement : sur un autre Mac, il faut l'autoriser au premier lancement (Réglages Système › Confidentialité et sécurité › « Ouvrir quand même » ; clic droit › « Ouvrir » sur macOS 14 et antérieur). Avec un certificat « Developer ID » :

```bash
xcrun notarytool store-credentials panoptes   # une seule fois
SIGN_ID="Developer ID Application: … (TEAMID)" NOTARY_PROFILE=panoptes bash build.sh
```

## Publier une nouvelle version

1. Mettez à jour `VERSION` et `CHANGELOG.md`, puis poussez sur `main`.
2. Créez le tag correspondant :
   ```bash
   git tag v1.1.0 && git push origin v1.1.0
   ```
3. GitHub compile l'app, crée le DMG et publie la Release (workflow `.github/workflows/release.yml`). Le fichier `EasyIPMac.dmg` de la dernière Release est celui du bouton « Télécharger » de la page web.

À chaque envoi de code, le workflow `ci.yml` lance les tests et la compilation.

## Site web

Le site est dans `docs/` (HTML statique, publié par GitHub Pages sur `https://panoptes-prod.fr`) :

- `docs/index.html` : site de l'association (prestations, déroulement, outils, contact) ;
- `docs/easyip/` : page de l'app EasyIP Mac (FR/EN, clair/sombre) ;
- `docs/CNAME` : domaine personnalisé. Configuration Pages et DNS OVH : voir [DNS-OVH.md](DNS-OVH.md).

Les liens de téléchargement de la page EasyIP viennent de `<meta name="repo">` dans `docs/easyip/index.html`.

Les captures d'écran viennent du mode démo de l'app, sans caméra ni réseau :
```bash
open -n "dist/EasyIP Mac.app" --args --demo            # ajouter -lang en pour l'anglais
```

## Tester sans caméra

```bash
python3 scripts/fake_camera.py &              # 2 caméras simulées (une hors réseau)
"dist/EasyIP Mac.app/Contents/MacOS/EasyIPMac" --integration-test
python3 scripts/fake_camera.py --locked       # simule des caméras allumées depuis plus de 20 min
```

`swift test` lance les tests unitaires : protocole comparé à la capture réelle, et validation des adresses.

## Organisation

| Dossier | Contenu |
|---|---|
| `Sources/EasyIPCore` | Protocole Panasonic (UDP 10669/10670), interfaces réseau, sockets, validation d'adresses |
| `Sources/EasyIPMac` | App SwiftUI : modèle, tableau, fiche caméra, journal, thème Pan-Optes |
| `Tests/EasyIPCoreTests` | Tests unitaires |
| `Packaging` | Info.plist, icône, logos clair/sombre, textes localisés, lisez-moi du DMG |
| `scripts/fake_camera.py` | Simulateur de caméras |
| `scripts/python` | Ancien outil en ligne de commande (`scan`, `set`), Python 3 sans dépendance |
| `docs` | Site web (GitHub Pages) |
| `.github/workflows` | Tests automatiques et publication des versions |

## Licence

MIT, voir [LICENSE](LICENSE).

## Points à connaître

- Le Mac doit être relié en Ethernet au même switch que les caméras. Le Wi-Fi et les VLAN bloquent souvent le broadcast.
- Une caméra n'accepte un changement d'IP que pendant les 20 minutes qui suivent sa mise sous tension.
- Le protocole a été déduit d'une capture d'EasyIP Setup Tool Plus et validé sur une AW-HE40. Cet outil n'est pas un logiciel Panasonic.
