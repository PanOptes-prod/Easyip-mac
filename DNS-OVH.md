# Mettre le site sur `panoptes-prod.fr` (GitHub Pages + DNS OVH)

Le site est le dossier `docs/` de ce dépôt :

| Adresse | Page |
|---|---|
| `https://panoptes-prod.fr/` | Site de l'association (`docs/index.html`) |
| `https://panoptes-prod.fr/easyip/` | Page de l'app EasyIP Mac (`docs/easyip/index.html`) |

Le fichier `docs/CNAME` contient le domaine. Si vous choisissez un autre domaine, modifiez ce fichier.

Comptez 15 minutes de manipulations, puis jusqu'à 24 h de propagation DNS (souvent moins d'une heure).

---

## Étape 1 — Activer GitHub Pages

1. Poussez la branche `main` sur GitHub.
2. Sur GitHub, dépôt **PanOptes-prod/Easyip-mac** › **Settings** › **Pages**.
3. **Source** : « Deploy from a branch ». **Branch** : `main`, dossier `/docs`. **Save**.
4. Champ **Custom domain** : `panoptes-prod.fr` (normalement prérempli grâce à `docs/CNAME`). **Save**.
   GitHub affiche un avertissement tant que le DNS n'est pas configuré : c'est normal.

> Le dépôt doit être **public** (GitHub Pages gratuit), ce qui est déjà le cas pour la page EasyIP.

## Étape 2 — Vérifier le domaine auprès de GitHub (recommandé)

Cela empêche quelqu'un d'autre d'utiliser votre domaine sur GitHub Pages.

1. GitHub › photo de profil › **Your organizations** › **PanOptes-prod** › **Settings** › **Pages** (menu de gauche) › **Add a domain**.
2. Saisissez `panoptes-prod.fr`. GitHub affiche un enregistrement **TXT** du type :
   - nom : `_github-pages-challenge-PanOptes-prod`
   - valeur : une suite de caractères
3. Ajoutez-le chez OVH (étape 3, ligne TXT), puis revenez cliquer **Verify**.

## Étape 3 — Zone DNS chez OVH

Espace client OVH › **Web Cloud** › **Noms de domaine** › `panoptes-prod.fr` › onglet **Zone DNS**.

### 3.1 Supprimer ce qui pointe vers OVH pour le site

Repérez les lignes dont le **sous-domaine est vide** (le domaine nu) ou `www` et dont le type est **A**, **AAAA** ou **CNAME** : elles pointent vers l'hébergement ou la page de parking OVH. Supprimez-les (icône « … » › Supprimer l'entrée).

⚠️ **Ne touchez pas** aux lignes **MX**, **SPF/TXT** (`v=spf1…`), **DKIM**, `autodiscover`, `mail`, etc. : elles font fonctionner l'adresse **contact@panoptes-prod.fr**.

Vérifiez aussi l'onglet **Redirection** : supprimez toute redirection existante vers `panoptes-prod.fr` ou `www`.

### 3.2 Ajouter les entrées GitHub Pages

Bouton **Ajouter une entrée**. Dans OVH, le champ « Sous-domaine » se remplit **sans** le domaine (laisser vide = domaine nu). TTL : laisser par défaut.

| Type | Sous-domaine | Cible |
|---|---|---|
| A | *(vide)* | `185.199.108.153` |
| A | *(vide)* | `185.199.109.153` |
| A | *(vide)* | `185.199.110.153` |
| A | *(vide)* | `185.199.111.153` |
| AAAA | *(vide)* | `2606:50c0:8000::153` |
| AAAA | *(vide)* | `2606:50c0:8001::153` |
| AAAA | *(vide)* | `2606:50c0:8002::153` |
| AAAA | *(vide)* | `2606:50c0:8003::153` |
| CNAME | `www` | `panoptes-prod.github.io.` *(avec le point final)* |
| TXT | `_github-pages-challenge-PanOptes-prod` | *valeur donnée par GitHub à l'étape 2* |

Les AAAA (IPv6) sont facultatives mais recommandées.

Avec la ligne `www`, GitHub redirige automatiquement `www.panoptes-prod.fr` vers `panoptes-prod.fr`.

## Étape 4 — Vérifier et activer le HTTPS

1. Dans un Terminal, vérifiez que le DNS répond (cela peut prendre un peu de temps) :
   ```bash
   dig +short panoptes-prod.fr
   ```
   ```bash
   dig +short www.panoptes-prod.fr
   ```
   Attendu : les quatre adresses `185.199.10x.153`, et `panoptes-prod.github.io.` pour `www`.
2. GitHub › dépôt › **Settings** › **Pages** : le message doit devenir « DNS check successful ».
3. Une fois le certificat émis (quelques minutes à une heure), cochez **Enforce HTTPS**.

## En cas de problème

| Symptôme | Cause probable |
|---|---|
| La page de parking OVH s'affiche encore | Ancienne entrée A non supprimée, ou cache DNS : attendre, ou tester en navigation privée / 4G. |
| « Enforce HTTPS » grisé | Le certificat n'est pas encore émis. Retirer puis remettre le domaine dans Settings › Pages relance l'émission. |
| Erreur 404 GitHub | Source Pages mal réglée (`main` / `/docs`) ou fichier `docs/CNAME` supprimé. |
| Les e-mails ne marchent plus | Une ligne MX ou TXT a été supprimée par erreur : la recréer (OVH › Zone DNS › « Restaurer » ou historique de la zone). |
