# ci-cd-m1

Projet de pipeline CI/CD avec **GitHub Actions**, appliqué à une petite application React TodoMVC.

L'application vient de [cypress-io/cypress-example-todomvc](https://github.com/cypress-io/cypress-example-todomvc) (licence MIT). Le projet porte sur la pipeline, pas sur l'application.

## Prérequis

- Node.js 22+
- Docker

## Lancer en local

```bash
npm install
npm run build
npm run serve
```

L'application est alors disponible à l'adresse affichée par `npm run serve` (le `baseUrl` de Cypress, `http://localhost:8888` par défaut).

## Lancer avec Docker

L'image est multi-stage : Node 22 construit l'application, puis nginx (branche stable, variante `alpine-slim`) sert uniquement les fichiers générés. Les paquets Alpine sont mis à jour pendant le build (`apk upgrade`).

```bash
docker build -t todomvc .
docker run -d --name todomvc -p 8080:80 todomvc
```

- Application : <http://localhost:8080>
- Health check : <http://localhost:8080/healthz> (renvoie `ok`)

Arrêter et supprimer le conteneur :

```bash
docker rm -f todomvc
```

## Lint

```bash
npm run lint      # ESLint avec correction automatique (usage local)
npm run lint:ci   # ESLint sans correction, échoue en cas d'erreur (usage CI)
npm run types     # Vérification des types TypeScript
```

## Tests

Les tests end-to-end et d'accessibilité sont écrits avec Cypress (32 tests). Les contrôles d'accessibilité utilisent axe-core, injecté par `cypress-axe`.

Contre le serveur local (lancer d'abord `npm run serve` dans un autre terminal) :

```bash
npx cypress run
```

Contre l'image Docker (conteneur lancé comme ci-dessus) :

```bash
npx cypress run --config baseUrl=http://localhost:8080
```

Mode interactif :

```bash
npx cypress open
```

## Pipeline CI/CD

### Branches

- **`dev`** : branche de travail. Chaque push est testé et produit une image de dev.
- **`main`** : ne reçoit que des merges de Pull Request. Chaque merge peut produire une release.

### Workflows

| Fichier | Déclencheur | Rôle |
|---|---|---|
| `dev.yml` | push sur `dev`, PR vers `main` | lint → build → test et scan en parallèle → image de dev (pas d'image sur une PR) → notification |
| `tag.yml` | push sur `main` | calcule la version et pousse le tag |
| `release.yml` | tag `v*` | lint → build → test et scan en parallèle → image de release → notification |
| `lint.yml` | réutilisable | ESLint + vérification des types |
| `build.yml` | réutilisable | construit l'image (avec cache) et la transmet aux autres jobs par artefact |
| `test.yml` | réutilisable | lance l'image construite et exécute les tests Cypress contre le conteneur |
| `scan.yml` | réutilisable | analyse les vulnérabilités de l'image avec Docker Scout |
| `push.yml` | réutilisable | tague et pousse sur GHCR l'image testée, sans la reconstruire |
| `notify.yml` | réutilisable | notification Google Chat et Discord, en parallèle |

Les actions composites de `.github/actions/` regroupent l'envoi des notifications : `notify-webhook` construit et envoie le message, `notify-discord` et `notify-google-chat` ne contiennent que la syntaxe propre à chaque canal.

Principes :

- **Arrêt au premier échec** : chaque job dépend du précédent (`needs`). Si le lint, le build ou les tests échouent, aucune image n'est publiée.
- **Vérifications en parallèle** : une fois l'image construite, les tests et le scan de vulnérabilités tournent en même temps. Le push attend les deux.
- **Image construite une seule fois** : l'image poussée sur GHCR est exactement celle qui a passé les tests (transmise par artefact entre les jobs).
- **Cache Docker** : les couches de l'image sont gardées dans le cache GitHub Actions entre deux runs (Buildx).
- **Tests sur une PR** : une PR vers `main` (depuis `dev` ou une branche de hotfix) lance le lint, le build, les tests et le scan sur le résultat du merge.

### Politique de sécurité de l'image

| Workflow | Vulnérabilités analysées | Effet |
|---|---|---|
| `dev.yml` | critiques et élevées, avec correctif disponible | alerte : l'image est publiée, la notification affiche ⚠️ |
| `release.yml` | critiques, avec correctif disponible | bloquant : aucune image de release n'est publiée |

Une image de dev n'est pas exposée aux utilisateurs : on alerte sans bloquer le travail. Une image de production ne doit contenir aucune faille critique corrigeable. Les failles élevées restent signalées à chaque push sur `dev`.

### Tags d'image et versions

| Origine | Tags de l'image sur GHCR |
|---|---|
| push sur `dev` | `dev` (dernière version de dev) et `dev-<sha court>` |
| tag Git `vX.Y.Z` | `vX.Y.Z` et `latest` (dernière release) |

La version est calculée automatiquement au merge dans `main`, à partir des commits ajoutés depuis le dernier tag :

| Commit | Version |
|---|---|
| `fix:` | patch : `v1.2.0` → `v1.2.1` |
| `feat:` | mineure : `v1.2.0` → `v1.3.0` |
| `feat!:` ou `BREAKING CHANGE` | majeure : `v1.2.0` → `v2.0.0` |
| autres (`ci:`, `docs:`, `chore:`…) | pas de nouvelle version |

Les PR vers `main` doivent être mergées avec **« Create a merge commit »** : un squash remplacerait les commits par un seul et fausserait le calcul de version.

### Secrets requis

| Secret | Usage |
|---|---|
| `RELEASE_TOKEN` | Jeton personnel (fine-grained, *Contents: Read and write*) pour pousser le tag. Un tag poussé avec `GITHUB_TOKEN` ne déclencherait pas `release.yml`. |
| `GOOGLE_CHAT_WEBHOOK` | URL du webhook de l'espace Google Chat |
| `DISCORD_WEBHOOK` | URL du webhook du salon Discord |
| `DOCKERHUB_USERNAME` | Identifiant Docker Hub, requis par Docker Scout |
| `DOCKERHUB_TOKEN` | Jeton Docker Hub en lecture seule, requis par Docker Scout |

`GITHUB_TOKEN` est fourni automatiquement à chaque run et sert à pousser les images sur GHCR.

## Actions externes utilisées

Ces actions ne sont pas écrites dans ce dépôt. Voici ce qu'elles font à notre place.

| Action | Ce qu'elle fait |
|---|---|
| `actions/checkout` | Télécharge le code du commit sur le runner, vide au départ. |
| `actions/setup-node` | Installe Node.js et met en cache le dossier npm (`~/.npm`). |
| `actions/upload-artifact` / `download-artifact` | Transmettent un fichier (ici l'image testée, `todomvc.tar`) d'un job à l'autre dans le même run. |
| `docker/setup-buildx-action` | Prépare Buildx, le constructeur d'images capable d'exporter son cache vers GitHub Actions. |
| `docker/build-push-action` | Construit l'image (équivalent de `docker build`), avec le cache `gha`. Le push est fait à part, sur l'image testée. |
| `docker/login-action` | Connexion au registre GHCR (équivalent de `docker login`). |
| `docker/metadata-action` | Calcule les tags de l'image selon des règles (`dev`, `dev-<sha>`, nom du tag Git) et met le nom en minuscules. |
| `docker/scout-action` | Liste les vulnérabilités connues (CVE) des paquets de l'image. Épinglée par SHA de commit plutôt que par tag. |
| `cypress-io/github-action` | Voir ci-dessous. |
| `mathieudutour/github-tag-action` | Voir ci-dessous. |

### `cypress-io/github-action`

Action officielle de Cypress. Dans `test.yml`, elle enchaîne :

1. `npm ci` (installation des dépendances) ;
2. la mise en cache de npm et du binaire Cypress (`~/.npm`, `~/.cache/Cypress`) ;
3. `npx cypress verify` (vérification du binaire) ;
4. l'attente de l'application (`wait-on` sur `/healthz`, 60 s maximum) ;
5. `npx cypress run --config baseUrl=http://localhost:8080`.

Les tests tournent sur le runner et visent le conteneur nginx lancé juste avant (port 8080).

### `mathieudutour/github-tag-action`

Utilisée dans `tag.yml`. Elle :

1. cherche le dernier tag existant ;
2. lit les commits ajoutés depuis ce tag ;
3. déduit l'incrément de version selon Conventional Commits (tableau ci-dessus) ;
4. crée le nouveau tag via l'API GitHub.

Avec `default_bump: false`, aucun tag n'est créé si les commits ne contiennent ni `feat` ni `fix`. L'action calcule un incrément depuis le dernier tag : un tag de départ `v0.0.0` a donc été posé sur le premier commit du dépôt.

## Glossaire

| Terme | Définition |
|---|---|
| **CI** (intégration continue) | Chaque modification poussée sur la branche commune est automatiquement construite et testée, pour détecter les erreurs au plus tôt. |
| **CD** (livraison / déploiement continu) | Les étapes après la CI sont automatisées : empaquetage, publication et déploiement d'une version testée, sans intervention manuelle. |
| **GHCR** (GitHub Container Registry) | Le registre d'images Docker de GitHub, à l'adresse `ghcr.io`. Les images sont rattachées au dépôt et à ses permissions. |
| **Cypress** | Outil de tests end-to-end : il pilote un vrai navigateur et vérifie l'application comme le ferait un utilisateur. |
| **Workflow** | Fichier YAML dans `.github/workflows/` décrivant un processus automatisé et ce qui le déclenche. |
| **Job** | Ensemble d'étapes exécutées sur une même machine. Les jobs tournent en parallèle, sauf s'ils dépendent l'un de l'autre (`needs`). |
| **Step** | Une étape d'un job : une commande (`run`) ou une action (`uses`). |
| **Runner** | Machine (ici Ubuntu, fournie par GitHub) qui exécute un job, neuve à chaque run et détruite ensuite. |
| **Workflow réutilisable** | Workflow déclenché par `workflow_call`, appelé par d'autres workflows au niveau d'un job. Évite de dupliquer lint, tests, etc. |
| **Action composite** | Action écrite dans le dépôt (`.github/actions/`), qui regroupe plusieurs étapes réutilisables dans un job. |
| **Artefact** | Fichier produit par un job et conservé pendant le run, pour qu'un autre job le récupère. |
| **Secret** | Valeur sensible (jeton, URL de webhook) stockée chiffrée dans les réglages du dépôt et masquée dans les logs. |
| **GITHUB_TOKEN** | Jeton temporaire créé par GitHub à chaque run, avec les droits définis par `permissions`. |
| **PAT** (Personal Access Token) | Jeton personnel lié à un compte. Ici, il permet au tag créé par la CI de déclencher la release. |
| **Multi-stage build** | Dockerfile en plusieurs étapes : une image lourde pour construire, une image légère pour servir. Seule la dernière forme l'image finale. |
| **Buildx** | Constructeur d'images moderne de Docker (basé sur BuildKit), capable d'exporter son cache vers un stockage externe. |
| **Cache de couches** | Chaque instruction du Dockerfile produit une couche. Une couche inchangée est réutilisée au lieu d'être reconstruite. |
| **Health check** | Point d'accès (`/healthz`) qui indique si l'application répond. Utilisé par Docker, la CI et plus tard Kubernetes. |
| **Pull Request** (PR) | Demande de fusion d'une branche dans une autre, avec les vérifications de la CI avant le merge. |
| **Conventional Commits** | Convention de messages de commit (`feat:`, `fix:`, `ci:`…) qui rend l'historique lisible et permet de calculer la version automatiquement. |
| **SemVer** (Semantic Versioning) | Numérotation `MAJEUR.MINEUR.PATCH` : majeur pour un changement incompatible, mineur pour une fonctionnalité, patch pour une correction. |
| **Tag Git** | Étiquette fixe posée sur un commit, ici le numéro de version (`v0.1.0`). |
| **Webhook** | URL qui reçoit des messages par requête HTTP. Ici, elle permet à la CI de poster dans Google Chat et Discord. |
| **CVE** (Common Vulnerabilities and Exposures) | Identifiant public d'une faille de sécurité connue (`CVE-2026-...`), avec sa gravité et les versions corrigées. |
| **Scan de vulnérabilités** | Comparaison des paquets d'une image avec les bases de CVE, pour repérer les versions affectées. |
| **Surface d'attaque** | Ensemble de ce qu'un attaquant peut viser. Moins l'image contient de paquets, moins elle offre de failles possibles. |
| **Épinglage par SHA** | Référencer une action par l'empreinte de son commit plutôt que par un tag, qu'un attaquant pourrait déplacer vers du code malveillant. |
