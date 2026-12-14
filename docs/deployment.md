# Déploiement avec Coolify

Le site `boardo.app` tourne sur le VPS OVH (`51.91.96.196`, `2001:41d0:42b:5a::1`) sous **Coolify** ([coolify.smnb.fr](https://coolify.smnb.fr)), comme l'API (`api.boardo.app`). Il remplace l'ancien déploiement alwaysdata (scp de `.output` puis redémarrage du site par l'API alwaysdata).

## Ce que contient le dépôt

| Fichier | Rôle |
| --- | --- |
| [`Dockerfile`](../Dockerfile) | Construit le site avec pnpm (version de `packageManager`), puis lance `node .output/server/index.mjs` en utilisateur `node` sur le port 3000. |
| [`compose.coolify.yaml`](../compose.coolify.yaml) | Service unique `web`, variables Resend obligatoires et healthcheck sur `/fr`. |
| [`scripts/deploy-coolify.sh`](../scripts/deploy-coolify.sh) | Fixe le commit construit dans Coolify, lance le déploiement, attend `finished`, puis vérifie l'URL publique. |
| [`.github/workflows/deploy.yml`](../.github/workflows/deploy.yml) | À chaque push et pull request : construit l'image et teste `/`, `/fr`, `/en`, `/sitemap.xml`. Sur `main`, déploie via Coolify si `DEPLOY_ENABLED` vaut `true`. |

L'image est construite **sur le VPS** par Coolify : les binaires `sharp` (redimensionnement des images `/_ipx/`) correspondent donc à l'architecture du serveur.

## Créer l'application dans Coolify

1. Projet **Boardo** → *New Resource* → *Private Repository (with GitHub App)* → dépôt `simonbotte/Boardo-web`, branche `main`.
2. *Build Pack* : **Docker Compose**, *Docker Compose Location* : `/compose.coolify.yaml`.
3. Domaine du service `web` : `https://boardo.app:3000` (le `:3000` indique à Traefik le port du conteneur ; l'URL publique reste `https://boardo.app`). Pour vérifier avant de toucher au DNS, mettre d'abord le domaine `sslip.io` proposé par Coolify, sous la forme `http://….sslip.io:3000`.
4. Variables d'environnement (Coolify les détecte depuis le fichier Compose) :

   | Variable | Valeur |
   | --- | --- |
   | `NUXT_RESEND_API_KEY` | Clé API Resend (ancien secret GitHub `RESEND_API_KEY`). |
   | `NUXT_CONTACT_EMAIL_FROM` | Expéditeur vérifié dans Resend, par exemple `Boardo <contact@smnb.fr>` (ancien secret `RESEND_EMAIL`). |

   Ce sont des variables d'exécution : Nuxt les lit au démarrage du serveur, pas au build. Ne pas cocher *Build Variable*.
5. *Advanced* → désactiver **Auto Deploy** : c'est GitHub Actions qui déclenche le déploiement d'un commit dont l'image a été construite.
6. *Deploy*. Le conteneur doit passer *healthy*.

## Basculer le DNS

Le DNS de `boardo.app` est chez alwaysdata (`dns1.alwaysdata.com`, `dns2.alwaysdata.com`), qui héberge aussi le courrier (`MX mx1/mx2.alwaysdata.com`). On ne change que les enregistrements web de l'apex :

| Enregistrement | Avant (alwaysdata) | Après (VPS) |
| --- | --- | --- |
| `boardo.app A` | `185.31.40.14` | `51.91.96.196` |
| `boardo.app AAAA` | `2a00:b6e0:1:20:5::1` | `2001:41d0:42b:5a::1` |

Changer **les deux** : Let's Encrypt privilégie l'IPv6, et un `AAAA` resté chez alwaysdata ferait échouer le certificat. Garder `MX` et les autres enregistrements tels quels.

Une fois le DNS propagé, mettre le domaine `https://boardo.app:3000` dans Coolify et redéployer : Traefik obtient le certificat. Ensuite seulement, arrêter le site chez alwaysdata (sans supprimer le domaine ni le courrier).

## GitHub

Variables de dépôt :

| Variable | Valeur |
| --- | --- |
| `DEPLOY_ENABLED` | `true` (à activer une fois l'application Coolify créée) |
| `COOLIFY_URL` | `https://coolify.smnb.fr` |
| `COOLIFY_APP_UUID` | UUID de l'application, visible dans son URL Coolify |
| `DEPLOY_HEALTH_URL` | `https://boardo.app/fr` |

Secret de l'environnement `production` : `COOLIFY_TOKEN`, jeton API Coolify avec les droits *read*, *write* et *deploy* (le même que pour l'API convient). L'API Coolify doit rester activée (*Settings → Advanced*).

Les secrets de l'ancien déploiement ne servent plus et peuvent être supprimés : `HOST`, `USERNAME`, `PORT`, `SSHKEY`, `TARGET`, `AD_API_KEY`, `AD_SITE_ID`, `RESEND_API_KEY`, `RESEND_EMAIL`.

## Tester l'image en local

```bash
docker build --tag boardo-web .
docker run --rm --publish 3000:3000 --env-file .env boardo-web
```
