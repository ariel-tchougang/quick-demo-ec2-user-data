# Quick Demo : EC2 User Data

*English version: [README.md](README.md)*

**Durée :** environ 12 minutes (+ 5 minutes de préparation avant le cours)
**Format :** 100 % console, visuel : tout se passe dans l'assistant de lancement, le navigateur et un shell Session Manager.
**Histoire :** on amorce un serveur web avec un script trouvé « sur Internet ». L'instance tourne, la page s'affiche... avec des **valeurs vides**. On diagnostique comme un opérateur, on comprend pourquoi (IMDSv2), on corrige, et on découvre au passage que **le user data ne s'exécute qu'une seule fois**. Final : une page « flashy » que les apprenants ouvrent sur leur téléphone grâce à un QR code.

## Fichiers

| Fichier | Rôle dans la démo |
|---|---|
| [user-data/01-minimal.sh](user-data/01-minimal.sh) | Le user data le plus simple : Apache + page statique. Pour un premier contact, ou pour répéter |
| [user-data/02-imdsv1-broken.sh](user-data/02-imdsv1-broken.sh) | **Cassé volontairement** : lit les métadonnées à l'ancienne (IMDSv1, sans jeton). Lance l'histoire |
| [user-data/03-imdsv2-fixed.sh](user-data/03-imdsv2-fixed.sh) | Le correctif : même page, métadonnées lues avec un jeton IMDSv2 |
| [user-data/04-status-card.sh](user-data/04-status-card.sh) | Carte propre « quelle instance a répondu ? ». Réutilisable pour les démos load balancer / Auto Scaling, et comme instance de la [démo metadata](../quick-demo-ec2-instance-metadata/README.fr.md) |
| [user-data/05-flashy.sh](user-data/05-flashy.sh) | Le final : carte + horloge en direct + météo + QR code. Version réparée de l'ancien `flashy-user-data.txt` |
| [user-data/06-cloud-config.yaml](user-data/06-cloud-config.yaml) | Bonus : la même page **déclarée** en `#cloud-config` au lieu d'être scriptée |

Les scripts de `user-data/` visent **Amazon Linux 2023** (Amazon Linux 2 est en fin de support depuis le 30 juin 2026). Pour Debian, Ubuntu, Red Hat Enterprise Linux, AlmaLinux ou Rocky Linux, prendre les mêmes fichiers dans `user-data-debian-family/` ou `user-data-redhat-family/` : voir [Autres distributions Linux](#autres-distributions-linux).

Chaque page affiche aussi le **système d'exploitation et sa version** : la salle voit quelle AMI a répondu.

### Ce qui était cassé dans les anciens fichiers

| Ancien fichier | Problème | Corrigé dans |
|---|---|---|
| `flashy-user-data.txt` | `yum install httpd git qrencode` : `qrencode` n'est pas dans les dépôts AL2023, et dnf rejette **toute** la transaction, donc Apache n'était pas installé du tout. Aussi : `wttr.in` appelé sans délai d'attente, page 404 injectée quand il n'y a pas d'IP publique, emoji qui casse un déploiement CloudFormation depuis Windows | `05-flashy.sh` (QR code dessiné par le navigateur, délai de 5 s + validation, valeurs de repli, ASCII pur) |
| `examples.txt`, exemple 1 | Appels IMDSv1 sans jeton : `401` sur AL2023, valeurs vides | `02` (gardé cassé exprès) puis `03` |
| `examples.txt`, exemple 2 | Fonctionnait, mais `-v` et `-w "\n"` polluaient les logs et les variables | `03` |
| `user-data.bash` | `service httpd start` sans `enable` (plus d'Apache après un reboot), 100 lignes `echo >>` aux guillemets cassés, page dupliquée si relancé | `04-status-card.sh` |

## Avant le cours (5 min)

1. Choisir sa Région et vérifier que le **VPC par défaut** existe.
2. **Recommandé :** un rôle IAM pour Session Manager (partagé avec la démo metadata). IAM > Roles > Create role > *AWS service* > *EC2* > politique `AmazonSSMManagedInstanceCore` > nom `quick-demo-ec2-ssm-role`.
   Sans lui, utiliser **EC2 Instance Connect** (nécessite SSH 22 en entrée dans le security group).
3. **Pré-lancer le final** pour ne pas l'attendre en cours : une instance `flashy-demo` avec [05-flashy.sh](user-data/05-flashy.sh), avec les mêmes réglages d'assistant qu'à l'étape 1 ci-dessous. Vérifier la page et le QR code.
4. Ouvrir les scripts dans un éditeur, prêts à copier.

## La démo (~12 min)

### 1. Lancer avec un script « trouvé sur Internet » (3 min)
EC2 > **Launch instance** :
- Nom `user-data-demo`, AMI **Amazon Linux 2023**, type `t3.micro`, paire de clés : **Proceed without a key pair**.
- Network settings : cocher **Allow HTTP traffic from the internet**.
- Advanced details > **IAM instance profile** : `quick-demo-ec2-ssm-role`.
- Advanced details > **User data** : coller [02-imdsv1-broken.sh](user-data/02-imdsv1-broken.sh). Le présenter comme *« un script classique d'article de blog : il installe Apache et affiche la Région et l'AZ »*. **Ne pas** révéler qu'il est cassé.
- **Launch instance**.

Pendant le démarrage (1 à 2 minutes) :
> 💬 *Le user data est confié à **cloud-init**, qui l'exécute **une seule fois, au premier démarrage, en root**. Pas de sudo, pas d'humain : tout ce que le script affiche part dans un fichier de log. Limite : 16 Ko.*

### 2. Le symptôme (1 min)
Ouvrir `http://<IP publique>` (taper **`http://`** explicitement, les navigateurs tentent d'abord HTTPS).

La page affiche : **« Hello from region  in Availability Zone  »** : valeurs vides. Seule la ligne *Operating system* est remplie : le script la lit dans un fichier local, pas dans le service de métadonnées.

> **L'effet recherché :** tout *a l'air* de fonctionner. Instance en cours d'exécution, 2/2 status checks, page servie. La panne est **silencieuse**, et c'est exactement ce qui arrive en vrai. Demander à la salle : *« Le script s'est-il exécuté ? Comment le savoir ? »*

### 3. Diagnostiquer comme un opérateur (3 min)
Se connecter : instance > **Connect** > **Session Manager** > Connect.
```bash
sudo cloud-init status --long          # status: done -> pour cloud-init, le script a « réussi »
sudo tail -n 15 /var/log/cloud-init-output.log   # la sortie du script : dnf, rien d'alarmant
sudo cat /var/lib/cloud/instance/user-data.txt   # le script tel que l'instance l'a reçu
```
Le script s'est bien exécuté. Le problème vient donc des appels aux métadonnées. Rejouons-en un en regardant le **code HTTP** :
```bash
curl -s -o /dev/null -w "%{http_code}\n" http://169.254.169.254/latest/meta-data/placement/region
```
**`401`** : le service de métadonnées est bien là, mais il **refuse** la requête. Dans la console, instance > onglet **Details** : **IMDSv2 = Required**.

> 💬 *Le script utilise IMDSv1 (un simple GET). Les instances Amazon Linux 2023 exigent **IMDSv2** : obtenir d'abord un jeton avec un PUT, puis l'envoyer dans un en-tête à chaque appel. `curl -s` masque l'erreur et bash continue : les variables restent vides.*

### 4. Le correctif (2 min)
Montrer le protocole IMDSv2 en 2 temps, à la main, dans le même shell :
```bash
TOKEN=$(curl -s -X PUT http://169.254.169.254/latest/api/token -H "X-aws-ec2-metadata-token-ttl-seconds: 300")
curl -s -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/placement/region; echo
```
La Région apparaît. C'est exactement ce que fait [03-imdsv2-fixed.sh](user-data/03-imdsv2-fixed.sh) : montrer à l'écran la différence avec 02 (le jeton, puis `-H` à chaque appel).

> 💬 *Pourquoi ne pas simplement repasser l'instance en IMDSv1 ? Parce que le PUT + l'en-tête personnalisé bloquent la plupart des attaques **SSRF** : une application web vulnérable qu'on piège pour aller chercher une URL ne sait en général envoyer qu'un simple GET, et ne peut donc pas voler les identifiants IAM de l'instance. On corrige le script, pas le réglage de sécurité.*

Lancer une **deuxième** instance avec le correctif : mêmes réglages d'assistant, nom `user-data-fixed`, user data = `03-imdsv2-fixed.sh`. Elle démarre pendant l'étape suivante.

### 5. « On ne pourrait pas juste modifier le user data ? » (2 min)
Sur la **première** instance :
1. **Instance state** > **Stop instance**, attendre *Stopped*.
2. **Actions** > **Instance settings** > **Edit user data** : remplacer par `03-imdsv2-fixed.sh`, **Save**. (Possible uniquement quand l'instance est arrêtée.)
3. **Instance state** > **Start instance**, puis rouvrir la page (**nouvelle IP publique** : pas d'Elastic IP).

La page est **toujours cassée**.

> **L'effet recherché :** les apprenants s'attendent à ce que le nouveau script s'exécute. Ce n'est pas le cas : cloud-init exécute le user data **une fois par instance**, et l'ID d'instance n'a pas changé. Pendant ce temps, `user-data-fixed` affiche les bonnes valeurs.
> 💬 *Le user data est un mécanisme d'**amorçage**, pas un outil de configuration. Pour faire évoluer un serveur : le remplacer (nouvelle instance, nouvelle version de launch template), ou utiliser un outil de configuration (Systems Manager Run Command / State Manager, Ansible...).*

### 6. Final : la page flashy (1 min)
Ouvrir l'instance `flashy-demo` pré-lancée dans le navigateur et montrer le QR code : les apprenants le scannent et ouvrent la page sur leur téléphone. Montrer l'ID d'instance, l'AZ, la météo « près du data center », le bouton mode sombre.

> 💬 *Un seul script bash, et l'instance se configure toute seule au lancement. Derrière un load balancer, la même idée montre quelle instance a répondu à chaque requête.*

### Conclusion (30 s)
- User data = **premier démarrage**, **root**, **une seule fois**, logs dans `/var/log/cloud-init-output.log`.
- Le user data **n'est pas secret** : lisible dans la console (Edit user data) et par n'importe quel processus de l'instance (`/latest/user-data`). Ne jamais y mettre de mots de passe : utiliser Secrets Manager ou Parameter Store. Suite : la [démo metadata](../quick-demo-ec2-instance-metadata/README.fr.md).
- Les installations longues ralentissent chaque lancement (et chaque scale-out d'Auto Scaling) : les intégrer à une AMI (EC2 Image Builder) et garder le user data pour le dernier kilomètre.
- En production, le user data vit dans un **launch template**.

## Variantes optionnelles

- **Prouver que c'est IMDSv1 :** relancer 02 avec Advanced details > **Metadata version** = *V1 and V2 (token optional)* : la page fonctionne. Puis expliquer pourquoi AWS exige désormais V2 par défaut (et la métrique CloudWatch `MetadataNoToken`, qui sert à trouver les appelants IMDSv1 avant d'imposer V2).
- **`#cloud-config` (2 min) :** lancer [06-cloud-config.yaml](user-data/06-cloud-config.yaml) : même résultat, sans curl ni jeton. cloud-init connaît déjà les métadonnées (`cloud-init query --all`). Déclaratif contre impératif. La ligne de l'OS vient aussi de cloud-init, en version courte (`amzn 2023`, `ubuntu 24.04`, `rocky 9.9`...), alors que les scripts affichent le nom complet.
- **Grands débutants :** commencer par [01-minimal.sh](user-data/01-minimal.sh) avant 02.

## Autres distributions Linux

La démo se déroule de la même façon sur d'autres AMI. Prendre les fichiers de même numéro dans le dossier de la famille :

| Dossier | AMI | Utilisateur SSH (si besoin) | Agent Session Manager |
|---|---|---|---|
| [user-data/](user-data/) | Amazon Linux 2023 | `ec2-user` | Préinstallé |
| [user-data-debian-family/](user-data-debian-family/) | Debian 12/13, Ubuntu Server 24.04 LTS | `admin` (Debian), `ubuntu` (Ubuntu) | Préinstallé sur Ubuntu, installé par les scripts sur Debian |
| [user-data-redhat-family/](user-data-redhat-family/) | Red Hat Enterprise Linux, AlmaLinux, Rocky Linux 9/10 | `ec2-user` (RHEL, AlmaLinux), `rocky` (Rocky) | Installé par les scripts |

Ce qui change dans les scripts (chaque fichier l'explique dans son en-tête) :

- **Famille Debian :** d'abord `apt-get update`, puis le paquet et le service `apache2` (pas `httpd`). `DEBIAN_FRONTEND=noninteractive` pour qu'aucune question ne bloque le script, et 5 minutes d'attente du verrou apt, car Ubuntu peut lancer ses propres mises à jour au premier démarrage. Dans 06, `defer: true` écrit la page après l'installation d'Apache.
- **Famille Red Hat :** les mêmes `dnf` et `httpd` qu'Amazon Linux. En plus, le port 80 est ouvert dans **firewalld** s'il tourne (la plupart des images cloud ne le lancent pas). **SELinux** est en mode enforcing : une page créée dans `/var/www/html` reçoit le bon label, mais dans 06 cloud-init l'écrit avant l'installation d'Apache, d'où un `restorecon` dans `runcmd`.
- **Les deux familles :** si l'AMI n'a pas l'**agent Session Manager** (Debian, RHEL, AlmaLinux, Rocky Linux), le script le télécharge depuis le bucket S3 de la Région de l'instance et le démarre, en `amd64` ou `arm64` (Graviton). Ubuntu l'a déjà (en snap) : le bloc est sauté. La Région vient de `cloud-init query v1.region`, pas du service de métadonnées : 02 ne reste cassé que là où on le veut.

Ce qui change dans la démo :

- **Étape 1, Metadata version :** Amazon Linux 2023 exige IMDSv2. Avec une autre AMI, l'assistant peut proposer *V1 and V2 (token optional)*, et alors 02 fonctionne et il n'y a plus d'histoire. Choisir explicitement Advanced details > **Metadata version** = *V2 only (token required)*.
- **Étape 1, connexion :** rien ne change. Attacher le rôle IAM `quick-demo-ec2-ssm-role` comme d'habitude : les scripts installent l'agent là où il manque, et l'étape 3 utilise Session Manager sur toutes les AMI. Les commandes de diagnostic sont les mêmes : toutes ces AMI utilisent cloud-init. En secours, choisir une **paire de clés**, autoriser **SSH (22)** en entrée depuis votre IP, et se connecter avec instance > **Connect** > **SSH client**, avec l'utilisateur du tableau ci-dessus.
- **AlmaLinux et Rocky Linux** viennent de l'AWS Marketplace : gratuites, mais il faut accepter les conditions une fois par compte. **RHEL** ajoute une licence facturée à l'heure, affichée dans l'assistant.
- Les installations sont un peu plus longues que sur Amazon Linux : compter 2 à 3 minutes avant que la page soit prête.

**Testé** le 7 décembre 2026, dans des conteneurs Docker (Amazon Linux 2023, Debian 13, Ubuntu 24.04, Rocky Linux 9, AlmaLinux 9, RHEL 9 UBI), avec un faux service de métadonnées qui exige le jeton : chaque script installe Apache et écrit sa page avec le bon OS. 02 affiche des valeurs vides, et 03 à 05 affichent les métadonnées. L'agent Session Manager (version 3.3.5828.0) est téléchargé depuis le bucket `eu-central-1` et installé sur Debian, Rocky Linux et AlmaLinux, et sauté quand le snap d'Ubuntu est là. Les paquets `arm64` existent dans le bucket. Les trois `06-cloud-config.yaml` passent `cloud-init schema`. **Pas encore testé sur EC2 :** firewalld et SELinux sur une vraie instance, la Metadata version proposée par l'assistant pour ces AMI, l'enregistrement de l'agent auprès de Session Manager, et les lignes jinja de 06.

## Dépannage

| Symptôme | Cause / correction |
|---|---|
| La page ne s'affiche pas | Attendre 1 à 2 minutes (dnf install). Taper `http://` explicitement. Vérifier la règle HTTP entrante et l'IP publique |
| `cloud-init status` indique `running` | Le script n'est pas terminé : `sudo cloud-init status --wait` |
| `cloud-init status` indique `error` | Lire `/var/log/cloud-init-output.log` (sortie du script) et `/var/log/cloud-init.log` (cloud-init lui-même) |
| `/bin/bash^M: bad interpreter` dans le log | Le script a des fins de ligne Windows (CRLF). Les fichiers fournis sont en LF ; vérifier son éditeur avant de copier |
| Session Manager : *not connected* | Pas de rôle IAM, ou l'agent ne s'est pas encore enregistré (attendre 1 min). Attacher le rôle : Actions > Security > Modify IAM role. Sinon, EC2 Instance Connect |
| Page flashy : météo *unavailable* | wttr.in est un service tiers gratuit (indisponible ou limité). Le reste de la page fonctionne |
| Page flashy : pas de QR code | Le navigateur n'atteint pas cdnjs.cloudflare.com (proxy d'entreprise). Le bloc est masqué automatiquement |
| 06 : la page affiche `{{ v1.region }}` tel quel | La première ligne n'est pas exactement `## template: jinja`, ou elle a été perdue au copier-coller |
| Debian/Ubuntu : `Could not get lock /var/lib/dpkg/lock-frontend` dans le log | Les mises à jour d'Ubuntu ont gardé apt plus de 5 minutes. Relancer, ou augmenter `DPkg::Lock::Timeout` |
| Famille Red Hat : `403 Forbidden` | Label SELinux : la page a été déplacée là au lieu d'y être créée. `sudo restorecon -R /var/www/html` |
| Famille Red Hat : la page ne répond pas, mais `systemctl status httpd` est bon | Un pare-feu local bloque le port 80. Les scripts l'ouvrent dans firewalld ; avec un autre pare-feu, l'ouvrir dedans |
| Famille Debian ou Red Hat : Session Manager *not connected* pendant plusieurs minutes | L'agent arrive avec le user data : il ne s'enregistre qu'une fois installé par le script. Vérifier le rôle IAM, puis le téléchargement de l'agent dans le log système (Actions > Monitor and troubleshoot > Get system log), ou se connecter en SSH |
| Autre AMI : 02 affiche la Région et l'AZ | L'instance accepte IMDSv1. La relancer avec **Metadata version** = *V2 only (token required)* |

## Checklist de répétition

- [ ] La **Metadata version** proposée par l'assistant est *V2 only (token required)* dans votre compte/Région (un réglage par défaut au niveau du compte peut la changer).
- [ ] 02 affiche des valeurs vides (et la commande `curl ... %{http_code}` renvoie `401`).
- [ ] 05 : météo affichée, QR code scannable depuis un téléphone en données mobiles, mode sombre.
- [ ] 06 : les variables jinja sont bien remplacées.
- [ ] Étape 5 : après Edit user data + start, la page est bien inchangée.
- [ ] Par curiosité, sur une instance : `dnf info qrencode` renvoie *No matching packages* (la cause racine de l'ancien flashy).
- [ ] Temps entre **Launch** et page disponible (en général 1 à 2 minutes).
- [ ] La ligne *Operating system* affiche l'AMI choisie.
- [ ] Avec une autre distribution : les points de [Autres distributions Linux](#autres-distributions-linux), sur l'AMI prévue en cours.

## Coût et nettoyage

`t3.micro` : environ **0,01 $ de l'heure** (éligible au Free Tier selon le compte), plus le volume racine gp3 de 8 Go. Avec RHEL, ajouter la licence à l'heure affichée dans l'assistant.

- Terminer `user-data-demo`, `user-data-fixed` et `flashy-demo` (et les instances des variantes).
- Supprimer les security groups **launch-wizard-N** créés par l'assistant (une fois les instances terminées).
- Garder `quick-demo-ec2-ssm-role` si vous faites aussi la démo metadata, sinon le supprimer.
