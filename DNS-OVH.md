# Mettre le site sur `pan-optes.fr` (GitHub Pages + DNS OVH)

Le site est le dossier `docs/` de ce dépôt :

| Adresse | Page |
|---|---|
| `https://pan-optes.fr/` | Site de l'association (`docs/index.html`) |
| `https://pan-optes.fr/easyip/` | Page de l'app EasyIP Mac (`docs/easyip/index.html`) |

Le fichier `docs/CNAME` contient le domaine. Si vous choisissez un autre domaine, modifiez ce fichier.

Comptez 15 minutes de manipulations, puis jusqu'à 24 h de propagation DNS (souvent moins d'une heure).

---

## Étape 1 — Activer GitHub Pages

1. Poussez la branche `main` sur GitHub.
2. Sur GitHub, dépôt **PanOptes-prod/Easyip-mac** › **Settings** › **Pages**.
3. **Source** : « Deploy from a branch ». **Branch** : `main`, dossier `/docs`. **Save**.
4. Champ **Custom domain** : `pan-optes.fr` (normalement prérempli grâce à `docs/CNAME`). **Save**.
   GitHub affiche un avertissement tant que le DNS n'est pas configuré : c'est normal.

> Le dépôt doit être **public** (GitHub Pages gratuit), ce qui est déjà le cas pour la page EasyIP.

## Étape 2 — Vérifier le domaine auprès de GitHub (recommandé)

Cela empêche quelqu'un d'autre d'utiliser votre domaine sur GitHub Pages.

Le dépôt appartient au **compte personnel** `PanOptes-prod` (pas à l'organisation `Pan-Optes`) : c'est ce compte qui doit vérifier le domaine. Un domaine vérifié par l'organisation `Pan-Optes` ne pourrait plus servir aux dépôts du compte `PanOptes-prod`.

1. Connecté en tant que `PanOptes-prod` : photo de profil › **Settings** (vos réglages personnels) › **Pages** (menu de gauche) › **Add a domain**, ou directement <https://github.com/settings/pages>.
2. Saisissez `pan-optes.fr`. GitHub affiche un enregistrement **TXT** du type :
   - nom : `_github-pages-challenge-PanOptes-prod`
   - valeur : une suite de caractères
3. Ajoutez-le chez OVH (étape 3, ligne TXT), puis revenez cliquer **Verify**.

## Étape 3 — Zone DNS chez OVH

Espace client OVH › **Web Cloud** › **Noms de domaine** › `pan-optes.fr` › onglet **Zone DNS**.

### 3.1 Supprimer ce qui pointe vers OVH pour le site

Zone actuelle (relevée le 5 décembre 2026) : le domaine et `www` affichent la page d'accueil par défaut d'OVH (`213.186.33.5`, marqueur `3|welcome`). Aucun site n'y est hébergé, rien ne sera perdu.

| Type | Sous-domaine | Cible | Action |
|---|---|---|---|
| NS | *(vide)* | `dns16.ovh.net.` / `ns16.ovh.net.` | ✅ **Garder** (serveurs DNS) |
| MX | *(vide)* | `mx1` / `mx2` / `mx3.mail.ovh.net.` | ✅ **Garder** (réception des e-mails) |
| TXT | *(vide)* | `"v=spf1 include:mx.ovh.com -all"` | ✅ **Garder** (envoi des e-mails) |
| A | *(vide)* | `213.186.33.5` | ❌ Supprimer (page OVH, remplacée par GitHub) |
| TXT | *(vide)* | `"1\|www.pan-optes.fr"` | ❌ Supprimer (marqueur de l'hébergement OVH) |
| A | `www` | `213.186.33.5` | ❌ Supprimer (remplacée par le CNAME GitHub) |
| TXT | `www` | `"3\|welcome"` | ❌ Supprimer (**obligatoire** : un CNAME ne peut pas coexister avec une autre ligne sur `www`) |
| CNAME | `ftp` | `pan-optes.fr.` | ❌ Supprimer (FTP de l'hébergement OVH, sans objet avec GitHub Pages) |

Pour supprimer : icône « … » au bout de la ligne › **Supprimer l'entrée**.

Vérifiez aussi l'onglet **Redirection** : supprimez toute redirection existante vers le domaine ou `www`.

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

Avec la ligne `www`, GitHub redirige automatiquement `www.pan-optes.fr` vers `pan-optes.fr`.

### 3.3 Variante : tout faire en mode textuel

Onglet **Zone DNS** › **Modifier en mode textuel**, puis remplacez tout **sauf la ligne SOA** (laissez celle qu'OVH affiche) par :

```
        IN NS     dns16.ovh.net.
        IN NS     ns16.ovh.net.
        IN MX     1 mx1.mail.ovh.net.
        IN MX     5 mx2.mail.ovh.net.
        IN MX     100 mx3.mail.ovh.net.
        IN TXT    "v=spf1 include:mx.ovh.com -all"
        IN A      185.199.108.153
        IN A      185.199.109.153
        IN A      185.199.110.153
        IN A      185.199.111.153
        IN AAAA   2606:50c0:8000::153
        IN AAAA   2606:50c0:8001::153
        IN AAAA   2606:50c0:8002::153
        IN AAAA   2606:50c0:8003::153
www     IN CNAME  panoptes-prod.github.io.
_github-pages-challenge-PanOptes-prod    IN TXT    "VALEUR-DONNÉE-PAR-GITHUB"
```

Remplacez `VALEUR-DONNÉE-PAR-GITHUB` par la valeur de l'étape 2 (ou supprimez cette ligne et ajoutez-la plus tard).

## Étape 4 — Vérifier et activer le HTTPS

1. Dans un Terminal, vérifiez que le DNS répond (cela peut prendre un peu de temps) :
   ```bash
   dig +short pan-optes.fr
   ```
   ```bash
   dig +short www.pan-optes.fr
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
