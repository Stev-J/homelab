# Lab 02 — Active Directory, DNS, DHCP et GPO (pfSense en passerelle)

> ✅ **Terminé** — domaine, comptes, groupes, client, serveur de fichiers, quotas, GPO de lecteurs et de sécurité, politique de mots de passe, délégation helpdesk, clichés instantanés, accès restreint à pfSense et sauvegarde des GPO.

## 1. Objectif

Monter un petit système d'information d'entreprise tel qu'un technicien support N1/N2 le gère au quotidien :

- un domaine Active Directory avec une arborescence d'OU propre 
- des comptes utilisateurs par service, des comptes d'administration séparés et un compte de service 
- des groupes de sécurité organisés selon la méthode **AGDLP** 
- DNS et DHCP portés par le contrôleur de domaine
- un poste client Windows 11 joint au domaine
- un serveur de fichiers dédié avec un partage par service (droits AGDLP + énumération basée sur l'accès)
- des dossiers personnels (H:) limités par un quota, avec alerte avant blocage
- des lecteurs réseau montés automatiquement par GPO
- une politique de mots de passe et de verrouillage des comptes
- une délégation helpdesk : déverrouiller un compte et réinitialiser un mot de passe sans être administrateur
- des clichés instantanés pour restaurer un fichier supprimé ou écrasé
- des GPO de sécurité : panneau de configuration bloqué, administrateurs locaux des serveurs gérés par groupe
- une interface d'administration de pfSense accessible uniquement depuis le poste d'administration
- des scénarios support réalistes : première connexion, accès refusé, quota atteint, compte expiré, limitation horaire.

## 2. Environnement

| Élément | Détail |
|---|---|
| Hyperviseur | VMware Workstation |
| Pare-feu / passerelle | pfSense 2.9.2 (`fw01.lab.local`) — 2 Go RAM, 1 vCPU, 20 Go |
| Contrôleur de domaine | Windows Server 2022 Standard Évaluation (build 20348) |
| Serveur de fichiers | Windows Server 2022 — 2 vCPU, disque système 60 Go + disque de données 40 Go |
| Poste client | Windows 11 Pro 25H2 |
| Domaine | `lab.local` (NetBIOS : `LAB`) |

## 3. Schéma et plan d'adressage

```
                                                                  Internet
                                                                     │
                                                 ┌───────────────────┴───────────────────┐
                                                 │  NAT VMware — VMnet8 192.168.100.0/24 │
                                                 │  passerelle 192.168.100.2             │
                                                 └───────────────────┬───────────────────┘
                                                                     │
                                                            em0 (WAN, DHCP 192.168.100.128)
                                                            ┌────────┴────────┐
                                                            │     pfSense     │
                                                            └────────┬────────┘
                                                            em1 (LAN 10.0.10.254/24)
                                                                     │
                                                 ┌───────────────────┴───────────────────┐
                                                 │      VMnet2 — LAN 10.0.10.0/24        │
                                                 └───────┬───────────┬───────────┬───────┘
                                                         │           │           │
                                                   SRV-DC01      SRV-FS01      PC-01
                                                   10.0.10.10    10.0.10.11    DHCP (10.0.10.100)
                                                   AD DS · DNS   Fichiers      Windows 11 Pro
                                                   · DHCP        · FSRM
```

<p align="center">
  <img src="https://github.com/user-attachments/assets/b4c2b018-8514-45d8-98f7-29860e8ab456" width="450" alt="Croquis du schéma réseau">
  <br><i>Croquis à la main du réseau du lab</i>
</p>

### Réseaux VMware

| VMnet | Type | Réseau | Rôle |
|---|---|---|---|
| VMnet8 | NAT | 192.168.100.0/24, passerelle .2, DHCP .128 à .253 | WAN pfSense |
| VMnet2 | Personnalisé, sans DHCP, sans adaptateur hôte | 10.0.10.0/24 | LAN |

<p align="center">
  <img src="https://github.com/user-attachments/assets/5f8adf89-f55f-4077-b7a4-31c963b709ab" width="600" alt="Éditeur de réseau virtuel VMware">
  <br><i>Éditeur de réseau virtuel VMware : VMnet8 (NAT, WAN) et VMnet2 (LAN 10.0.10.0/24)</i>
</p>

### Adressage

| Machine | IP | Passerelle | DNS |
|---|---|---|---|
| pfSense WAN (em0) | DHCP — 192.168.100.128 | - | - |
| pfSense LAN (em1) | 10.0.10.254/24 | - | - |
| SRV-DC01 | 10.0.10.10/24 (fixe) | 10.0.10.254 | lui-même, redirecteur vers 10.0.10.254 |
| SRV-FS01 | 10.0.10.11/24 (fixe) — aussi poste d'administration | 10.0.10.254 | 10.0.10.10 |
| PC-01 | DHCP (10.0.10.100) | 10.0.10.254 | 10.0.10.10 |

## 4. Mise en place

### 4.1 pfSense

Depuis la console pfSense :

- **Option 1 — Assign Interfaces** : pas de VLAN, WAN = `em0`, LAN = `em1`.
- **Option 2 — Set interface IP address** : LAN en `10.0.10.254/24`, sans passerelle amont, **sans serveur DHCP** (c'est le DC qui distribue les adresses).
- **Option 7 — Ping host** : vérification avec `8.8.8.8`.

<p align="center">
  <img src="https://github.com/user-attachments/assets/69ae3f67-3537-4250-b914-6f51c77e0429" width="650" alt="Console pfSense : WAN et LAN configurés">
  <br><i>Console pfSense : WAN em0 en DHCP, LAN em1 en 10.0.10.254/24</i>
</p>

Puis depuis l'interface web (`https://10.0.10.254`) :

- **Assistant de configuration** : nom `fw01`, domaine `lab.local`, fuseau `Europe/Paris`, mot de passe `admin` changé.
- **Mise à jour** : *System → Update*, de 2.9.0 à **2.9.2**.

pfSense affiche un avertissement : le suffixe `.local` est réservé au mDNS (Bonjour, Avahi). Dans un lab isolé, ce n'est pas gênant. En entreprise, on prend un sous-domaine d'un vrai nom (`ad.entreprise.fr`).

<p align="center">
  <img src="captures/29-pfsense-assistant.png" width="520" alt="Assistant pfSense">
  &nbsp;
  <img src="captures/28-pfsense-mise-a-jour.png" width="380" alt="pfSense 2.9.2">
  <br><i>Assistant : nom fw01, domaine lab.local (avec l'avertissement sur .local) · pfSense à jour en 2.9.2</i>
</p>

### 4.2 Contrôleur de domaine — réseau

```powershell
Get-NetAdapter
New-NetIPAddress -InterfaceAlias "Ethernet0" -IPAddress 10.0.10.10 -PrefixLength 24 -DefaultGateway 10.0.10.254
Set-DnsClientServerAddress -InterfaceAlias "Ethernet0" -ServerAddresses 10.0.10.254
Rename-Computer -NewName SRV-DC01 -Restart
```

Tests : `ping 10.0.10.254`, `ping 8.8.8.8`, `ping google.fr`.

### 4.3 AD DS et DNS

Équivalent PowerShell de la promotion :

```powershell
Install-WindowsFeature AD-Domain-Services -IncludeManagementTools
Install-ADDSForest -DomainName "lab.local" -DomainNetbiosName "LAB" -InstallDns
```

Après redémarrage, redirecteur DNS vers pfSense :

```powershell
Set-DnsServerForwarder -IPAddress 10.0.10.254
```

### 4.4 DHCP

```powershell
Install-WindowsFeature DHCP -IncludeManagementTools
Add-DhcpServerInDC -DnsName "SRV-DC01.lab.local" -IPAddress 10.0.10.10
Add-DhcpServerv4Scope -Name "LAN" -StartRange 10.0.10.100 -EndRange 10.0.10.199 -SubnetMask 255.255.255.0
Set-DhcpServerv4OptionValue -ScopeId 10.0.10.0 -Router 10.0.10.254 -DnsServer 10.0.10.10 -DnsDomain "lab.local"
```

<p align="center">
  <img src="https://github.com/user-attachments/assets/771f0410-e703-49a4-a327-8dd1e3d0df93" width="420" alt="Pool d'adresses DHCP">
  &nbsp;
  <img src="https://github.com/user-attachments/assets/4720869a-205e-4132-84c9-d27b504bbd49" width="420" alt="Zone DNS lab.local">
  <br><i>Étendue DHCP : plage 10.0.10.100 à 10.0.10.199, options routeur, DNS et domaine</i>
</p>

### 4.5 Arborescence d'OU

```
lab.local
└── LAB
    ├── Comptes_Admin          comptes d'administration nominatifs (adm.*)
    ├── Comptes_De_Services    svc_glpi
    ├── Désactivés             comptes des salariés partis
    ├── Groupes
    │   ├── Domaine_Local      DL_*
    │   └── Globaux            GG_*
    ├── Postes
    │   ├── Bureautique        PC-01
    │   └── Production
    ├── Serveurs
    │   ├── Applications
    │   ├── Fichiers
    │   └── Impression
    └── Utilisateurs
        ├── Compta  ├── Direction  ├── Externes  ├── Informatique  └── Production
```

Le contrôleur de domaine reste dans l'OU par défaut **Domain Controllers** (voir § 6).

<p align="center">
  <img src="https://github.com/user-attachments/assets/3d297fae-c43b-4b0a-8bbb-fc150c4689d3" width="320" alt="Arborescence Active Directory (haut)"><br>
  <img src="https://github.com/user-attachments/assets/10cc61a1-5d1a-40ff-a2d2-33cc8a9d570c" width="320" alt="Arborescence Active Directory (suite)">
  <br><i>Console « Utilisateurs et ordinateurs Active Directory »</i>
</p>

### 4.6 Comptes

Tous les comptes sont créés **par script PowerShell** (`scripts/`) :

| Type | Détail |
|---|---|
| Utilisateurs | 18 comptes répartis en 5 services, changement de mot de passe obligatoire à la première connexion |
| Administration | 2 comptes séparés `adm.prenom.nom` pour les techniciens, distincts de leur compte de travail quotidien |
| Service | `svc_glpi` (lecture LDAP pour le futur lab GLPI) — mot de passe non expirant et non modifiable par l'utilisateur |
| Désactivé | 1 compte de salarié parti, déplacé dans `Désactivés` avec la date de départ en description |

### 4.7 Groupes — méthode AGDLP

Les **comptes** sont dans des **groupes globaux** (GG, par service), eux-mêmes membres de **groupes de domaine local** (DL, par ressource et niveau de droit). Les permissions ne sont jamais données directement aux utilisateurs.

| Dossier | Lecture (`DL_*_L`) | Modification (`DL_*_M`) |
|---|---|---|
| Commun | GG_Externes | GG_Compta, GG_Direction, GG_Informatique, GG_Production |
| Compta | GG_Direction | GG_Compta |
| Direction | — | GG_Direction |
| Informatique | — | GG_Informatique |
| Production | GG_Direction | GG_Production |

Deux niveaux seulement pour les utilisateurs. Un niveau « Écriture » sans suppression a été écarté : il empêche de renommer un fichier et casse l'enregistrement des documents Office (fichier temporaire, puis suppression et renommage). Le contrôle total, qui permet de changer les permissions, est réservé à l'équipe IT.

Autres groupes :

- `DL_Entreprise_CT` ← `GG_Admins_Serveurs` : contrôle total sur `\\SRV-FS01\Entreprise` ;
- `DL_Perso_CT` ← `GG_Admins_Serveurs` : contrôle total sur `\\SRV-FS01\Perso$` ;
- `DL_Helpdesk_ResetMdp` ← `GG_Informatique` : délégation de la réinitialisation des mots de passe ;
- `DL_Serveurs_AdminLocal` ← `GG_Admins_Serveurs` : administrateurs locaux des serveurs.

Nommage : `GG_<service>` = les personnes, `DL_<ressource>_<droit>` = l'accès (L = lecture, M = modification, CT = contrôle total). Chaque groupe a une description renseignée.

Vérification :

```powershell
Get-ADGroup -Filter * -SearchBase "OU=Domaine_Local,OU=Groupes,OU=LAB,DC=lab,DC=local" |
  ForEach-Object { [PSCustomObject]@{ Groupe = $_.Name; Membres = (Get-ADGroupMember $_ | Select-Object -ExpandProperty Name) -join ", " } } |
  Sort-Object Groupe | Format-Table -AutoSize
```

<p align="center">
  <img src="captures/09-groupes-dl-membres.png" width="750" alt="Groupes de domaine local et leurs membres">
  <br><i>Résultat : chaque groupe DL contient les groupes GG, jamais des utilisateurs</i>
</p>

### 4.8 Poste client

- PC-01 en DHCP : reçoit 10.0.10.100, passerelle .254, DNS .10, suffixe `lab.local`.
- Test du port LDAP avant jonction : `Test-NetConnection 10.0.10.10 -Port 389`.
- Jonction au domaine avec un **compte d'administration nominatif** (`LAB\adm.marc.fontaine`), pas avec le compte Administrateur.
- Objet ordinateur rangé dans `Postes\Bureautique`.

<p align="center">
  <img src="https://github.com/user-attachments/assets/7586dcff-9d4c-404f-a865-db23dcf388f2" height="240" alt="Jonction au domaine avec un compte admin nominatif">
  &nbsp;
  <img src="https://github.com/user-attachments/assets/d63c5c04-5d75-4ed0-94b6-770a2d170da0" height="240" alt="Bienvenue dans le domaine lab.local">
  <br><i>Jonction de PC-01 avec LAB\adm.marc.fontaine, puis confirmation « Bienvenue dans le domaine lab.local »</i>
</p>

### 4.9 Serveur de fichiers SRV-FS01

En production, on ne stocke pas les données des utilisateurs sur un contrôleur de domaine : les partages sont donc sur un serveur dédié.

**Réseau et domaine** — passage de l'adresse DHCP à une IP fixe, puis jonction au domaine directement dans la bonne OU :

```powershell
Set-NetIPInterface -InterfaceAlias "Ethernet0" -Dhcp Disabled
Remove-NetIPAddress -InterfaceAlias "Ethernet0" -AddressFamily IPv4 -Confirm:$false
Remove-NetRoute -InterfaceAlias "Ethernet0" -DestinationPrefix 0.0.0.0/0 -Confirm:$false
New-NetIPAddress -InterfaceAlias "Ethernet0" -IPAddress 10.0.10.11 -PrefixLength 24 -DefaultGateway 10.0.10.254
Set-DnsClientServerAddress -InterfaceAlias "Ethernet0" -ServerAddresses 10.0.10.10
Add-Computer -NewName SRV-FS01 -DomainName lab.local -OUPath "OU=Fichiers,OU=Serveurs,OU=LAB,DC=lab,DC=local" -Credential LAB\adm.marc.fontaine -Restart
```

**Zone DNS inversée** (sur le DC), pour que `nslookup` résolve aussi les adresses en noms :

```powershell
Add-DnsServerPrimaryZone -NetworkId "10.0.10.0/24" -ReplicationScope Domain
Add-DnsServerResourceRecordPtr -ZoneName "10.0.10.in-addr.arpa" -Name 10 -PtrDomainName "SRV-DC01.lab.local"
```

<p align="center">
  <img src="captures/01-srv-fs01-ou-fichiers.png" height="260" alt="SRV-FS01 dans l'OU Serveurs\Fichiers">
  &nbsp;
  <img src="captures/02-dns-zone-inverse.png" height="260" alt="nslookup avec zone inversée">
  <br><i>SRV-FS01 rangé dans Serveurs\Fichiers dès la jonction · nslookup résout le nom et l'adresse</i>
</p>

**Disque de données** — ajouté après l'installation (comme sur un serveur en service), initialisé en GPT, formaté en NTFS, lettre E:, nom `DATA`. Le système reste sur C:, les données sur leur propre disque.

<p align="center">
  <img src="captures/03-disque-non-alloue.png" width="420" alt="Disque 1 non alloué">
  &nbsp;
  <img src="captures/04-disque-data-sain.png" width="420" alt="Volume DATA (E:) sain">
  <br><i>Gestion des disques : disque ajouté (non alloué), puis volume DATA (E:) prêt</i>
</p>

Rôles installés : Serveur de fichiers + Gestionnaire de ressources du serveur de fichiers (FSRM).

### 4.10 Partage Entreprise (S:)

Un seul partage pour toute l'entreprise, un sous-dossier par service. Chacun reçoit le même lecteur S:, et l'**énumération basée sur l'accès (ABE)** ne lui montre que les dossiers qu'il a le droit d'ouvrir.

```
\\SRV-FS01\Entreprise      partage : Utilisateurs authentifiés en contrôle total, ABE activé
E:\Entreprise              Administrateurs, Système, DL_Entreprise_CT : contrôle total
│                          Utilisateurs authentifiés : lecture, « ce dossier seulement »
├── Commun                 DL_Commun_L       / DL_Commun_M
├── Compta                 DL_Compta_L       / DL_Compta_M
├── Direction              DL_Direction_L    / DL_Direction_M
├── Informatique           DL_Informatique_L / DL_Informatique_M
└── Production             DL_Production_L   / DL_Production_M
```

Choix de conception :

- **Droits de partage ouverts, filtrage en NTFS** : un seul endroit à gérer.
- **Héritage coupé à la racine** : par défaut, la racine d'un disque donne des droits au groupe *Utilisateurs*, donc à tout le domaine.
- **« Utilisateurs authentifiés » limité à « ce dossier seulement »** : tout le monde peut entrer dans Entreprise, mais ce droit ne descend pas dans les dossiers des services, et personne ne peut créer de dossier à la racine.
- **Aucun compte nominatif dans les ACL**, uniquement des groupes.
- **Contrôle total IT via `DL_Entreprise_CT`** plutôt que via *Administrateurs* : l'UAC filtre le groupe Administrateurs dans l'explorateur (voir § 6).

<p align="center">
  <img src="captures/05-partage-autorisations.png" height="300" alt="Autorisations du partage">
  &nbsp;
  <img src="captures/08-abe-active.png" height="300" alt="Énumération basée sur l'accès activée">
  <br><i>Droits de partage (Utilisateurs authentifiés) · ABE activé dans le Gestionnaire de serveur</i>
</p>

<p align="center">
  <img src="captures/06-ntfs-racine-entreprise.png" width="420" alt="NTFS de la racine Entreprise">
  &nbsp;
  <img src="captures/07-ntfs-compta.png" width="420" alt="NTFS du dossier Compta">
  <br><i>NTFS de la racine (4 entrées) · dossier Compta : DL du service + droits IT hérités</i>
</p>

Compta a été fait à la main pour comprendre chaque étape, les 4 autres dossiers par script, puis tout a été vérifié :

```powershell
foreach ($s in "Commun","Compta","Direction","Informatique","Production") {
    "--- $s ---"
    (Get-Acl "E:\Entreprise\$s").Access | Format-Table IdentityReference, FileSystemRights, IsInherited -AutoSize
}
```

### 4.11 Dossiers personnels (H:) et quotas

```
\\SRV-FS01\Perso$          partage caché ($), ABE activé
E:\Perso                   Administrateurs, Système, DL_Perso_CT : contrôle total
│                          Utilisateurs authentifiés : lecture, « ce dossier seulement »
├── camille.faure          camille.faure : modification      quota 1 Go
├── claire.martin          claire.martin : modification      quota 1 Go
└── ...                    18 dossiers
```

- **Création** : console AD → sélection des utilisateurs d'une OU → onglet *Profil* → *Connecter H: à* `\\SRV-FS01\Perso$\%username%`. La console crée chaque dossier avec ses droits et monte H: à chaque connexion.
- **Droits** : la console donne le contrôle total à l'utilisateur. Le script [`scripts/Set-PersoModification.ps1`](scripts/Set-PersoModification.ps1) le repasse en **Modification** sur tous les dossiers (un utilisateur ne doit pas pouvoir changer les droits).
- **Quota FSRM** : modèle `Perso 1 Go`, quota **inconditionnel**, alerte à 85 % dans le journal des événements, **appliqué automatiquement** à chaque sous-dossier de `E:\Perso` (existant ou futur).

<p align="center">
  <img src="captures/16-ntfs-racine-perso.png" width="420" alt="NTFS de la racine Perso">
  &nbsp;
  <img src="captures/18-ntfs-perso-camille.png" width="380" alt="NTFS du dossier perso de camille">
  <br><i>Racine Perso · dossier de camille : elle-même en Modification, droits IT hérités</i>
</p>

<p align="center">
  <img src="captures/17-quota-automatique.png" width="750" alt="Quota automatique FSRM">
  <br><i>FSRM : quota appliqué automatiquement à E:\Perso\* (1 Go par utilisateur)</i>
</p>

### 4.12 GPO de lecteurs réseau

| GPO (liée à l'OU `Utilisateurs`) | Paramètre | Effet |
|---|---|---|
| `U_Lecteur_S_Entreprise` | Préférences → Mappages de lecteurs : S: → `\\SRV-FS01\Entreprise`, action *Mettre à jour* | Lecteur **Entreprise (S:)** pour tout le monde |
| `U_Libelle_Lecteur_H` | Préférences → Registre : `HKCU\...\Explorer\MountPoints2\##SRV-FS01#Perso$#%LogonUser%`, valeur `_LabelFromReg` | H: s'affiche **« Mes documents Perso »** au lieu du chemin avec `$` |

Une seule GPO de lecteur suffit pour tous les services : c'est l'ABE qui adapte le contenu de S: à chaque utilisateur. Les comptes `adm.*` (OU `Comptes_Admin`) ne reçoivent pas les lecteurs.

<p align="center">
  <img src="captures/22-gpo-lecteur-s.png" height="300" alt="GPO lecteur S:">
  &nbsp;
  <img src="captures/23-ce-pc-h-et-s.png" height="200" alt="Lecteurs H: et S: sur PC-01">
  <br><i>Paramètre du lecteur S: · résultat sur PC-01 : H: (1 Go) et S:</i>
</p>

### 4.13 Poste d'administration et accès à pfSense

Par défaut, n'importe quel poste du LAN peut ouvrir la page de connexion de pfSense. Un utilisateur ne doit même pas la voir : l'interface d'administration n'est ouverte que depuis **SRV-FS01**, qui sert de poste d'administration (rebond).

Pourquoi SRV-FS01 et pas le DC : on n'utilise pas le contrôleur de domaine pour naviguer ou administrer d'autres équipements. Les outils d'administration (RSAT : AD, DNS, DHCP, GPMC) sont installés sur SRV-FS01, et tout s'administre depuis là.

```powershell
Install-WindowsFeature RSAT-AD-Tools, RSAT-DNS-Server, RSAT-DHCP, GPMC
```

Dans pfSense :

1. **Alias** `ADMIN_HOSTS` = `10.0.10.11` (*Firewall → Aliases*). Pour ajouter un poste d'admin plus tard, on modifie l'alias, pas les règles.
2. **Règles LAN**, dans cet ordre :

| # | Action | Source | Destination | Port | Description |
|---|---|---|---|---|---|
| 1 | Pass | `ADMIN_HOSTS` | This Firewall | 443 | Admin GUI depuis rebond |
| 2 | Block | LAN subnets | This Firewall | 80-443 | Bloque GUI pour les utilisateurs |
| 3 | Pass | LAN subnets | any | any | Default allow LAN to any rule |

3. **Règle anti-blocage désactivée** (*System → Advanced → Admin Access*) : elle autorise l'interface web à tout le LAN, avant toutes les autres règles.

pfSense lit les règles **de haut en bas et s'arrête à la première qui correspond**. La règle Block ne vise que le pare-feu lui-même : le DNS (53) et Internet restent ouverts pour tout le monde.

<p align="center">
  <img src="captures/30-pfsense-alias-admin-hosts.png" width="520" alt="Alias ADMIN_HOSTS">
  &nbsp;
  <img src="captures/32-pfsense-regles-lan.png" width="520" alt="Règles LAN">
  <br><i>Alias ADMIN_HOSTS · la règle Pass du rebond est au-dessus de la règle Block</i>
</p>

<p align="center">
  <img src="captures/33-pfsense-pc01-bloque.png" height="260" alt="PC-01 bloqué">
  &nbsp;
  <img src="captures/34-pfsense-fs01-ok.png" height="260" alt="SRV-FS01 autorisé">
  <br><i>Même compte admin : depuis PC-01, la page ne répond pas · depuis SRV-FS01, page de connexion pfSense</i>
</p>

Le filtrage se fait sur le **poste**, pas sur le compte : même avec `adm.marc.fontaine`, PC-01 n'a pas accès.

### 4.14 Politique de mots de passe et de verrouillage

Dans la **Default Domain Policy** (liée au domaine). Ces paramètres ne fonctionnent qu'à ce niveau : une GPO de mots de passe liée à une OU n'a aucun effet sur les comptes du domaine.

| Paramètre | Valeur |
|---|---|
| Longueur minimale | 12 caractères |
| Complexité | Activée |
| Historique | 24 mots de passe |
| Durée de vie maximale | 365 jours |
| Durée de vie minimale | 1 jour (empêche de repasser tout de suite à l'ancien mot de passe) |
| Seuil de verrouillage | 5 tentatives |
| Durée de verrouillage / réinitialisation du compteur | 15 minutes |

Vérification :

```powershell
Invoke-GPUpdate -Computer SRV-DC01 -Force -RandomDelayInMinutes 0
Get-ADDefaultDomainPasswordPolicy
```

<p align="center">
  <img src="captures/35-politique-mdp.png" width="460" alt="Stratégie de mot de passe">
  &nbsp;
  <img src="captures/36-politique-verrouillage.png" width="460" alt="Stratégie de verrouillage">
  <br><i>Stratégie de mot de passe · stratégie de verrouillage</i>
</p>

<p align="center">
  <img src="captures/37-politique-verifiee.png" width="560" alt="Get-ADDefaultDomainPasswordPolicy">
  <br><i>En haut, les anciennes valeurs (GPO pas encore appliquée) · en bas, après le gpupdate : 5 tentatives, 15 min, 365 jours</i>
</p>

**Test** : 5 mauvais mots de passe sur PC-01 avec `camille.faure` → compte verrouillé. Sur le DC, l'événement **4740** indique le compte verrouillé **et le poste d'où venaient les tentatives** (PC-01).

<p align="center">
  <img src="captures/38-compte-verrouille.png" height="260" alt="Compte verrouillé">
  &nbsp;
  <img src="captures/39-evenement-4740.png" height="260" alt="Événement 4740">
  <br><i>Ce que voit l'utilisateur · événement 4740 : camille.faure verrouillée, tentatives depuis PC-01</i>
</p>

### 4.15 Délégation helpdesk

Le technicien N1 doit pouvoir **déverrouiller un compte** et **réinitialiser un mot de passe**, sans être administrateur du domaine.

*Utilisateurs et ordinateurs AD* → clic droit sur l'OU `Utilisateurs` → **Délégation de contrôle** → groupe `DL_Helpdesk_ResetMdp` (membre : `GG_Informatique`) :

1. tâche courante : *Réinitialiser les mots de passe utilisateur et forcer le changement de mot de passe à la prochaine ouverture de session* ;
2. tâche personnalisée sur les **objets Utilisateur** : lecture et écriture de `lockoutTime` (le déverrouillage).

La délégation est sur l'OU `Utilisateurs` seulement : les comptes `adm.*` et les comptes de service restent hors de portée.

Le technicien travaille depuis son poste avec son compte habituel : RSAT installé sur PC-01 (*Paramètres → Système → Fonctionnalités facultatives → RSAT : Active Directory Domain Services*).

<p align="center">
  <img src="captures/41-delegation-lockouttime.png" width="380" alt="Délégation lockoutTime">
  &nbsp;
  <img src="captures/42-dsacls-helpdesk.png" width="560" alt="dsacls">
  <br><i>Droits sur lockoutTime · vérification avec dsacls : Reset Password, pwdLastSet, lockoutTime</i>
</p>

**Test avec `emma.lambert` (Informatique) sur PC-01** :

| Action | Résultat |
|---|---|
| Déverrouiller camille.faure | ✅ événement 4767 au nom d'emma.lambert |
| Réinitialiser son mot de passe, avec changement obligatoire | ✅ événement 4724 au nom d'emma.lambert |
| Mot de passe trop court | ✅ refusé par la politique |
| Supprimer l'OU Utilisateurs ou un compte | ✅ refusé |
| Réinitialiser le mot de passe de `adm.marc.fontaine` | ✅ « Accès refusé » |

<p align="center">
  <img src="captures/43-helpdesk-reset-camille.png" height="230" alt="Réinitialisation par le helpdesk">
  &nbsp;
  <img src="captures/44-mdp-refuse-politique.png" height="160" alt="Mot de passe refusé">
  <br><i>Réinitialisation + déverrouillage par emma · un mot de passe trop faible est refusé</i>
</p>

<p align="center">
  <img src="captures/45-evenement-4767-emma.png" width="460" alt="Événement 4767">
  &nbsp;
  <img src="captures/46-evenement-4724-emma.png" width="460" alt="Événement 4724">
  <br><i>Traçabilité sur le DC : déverrouillage (4767) et réinitialisation (4724) faits par LAB\emma.lambert</i>
</p>

<p align="center">
  <img src="captures/47-helpdesk-refus-suppression.png" height="170" alt="Suppression refusée">
  &nbsp;
  <img src="captures/48-helpdesk-refus-reset-admin.png" height="170" alt="Reset admin refusé">
  <br><i>Limites de la délégation : suppression refusée · mot de passe d'un compte admin refusé</i>
</p>

### 4.16 Clichés instantanés (versions précédentes)

Sur SRV-FS01, volume **E:** (*Propriétés → Clichés instantanés*) :

- limite de **4 094 Mo** sur E: ;
- planification **lundi-vendredi à 7 h et 12 h** (avant l'arrivée et à la pause de midi).

Les utilisateurs retrouvent eux-mêmes une ancienne version : clic droit sur le dossier → **Propriétés → Versions précédentes**. Ce n'est **pas une sauvegarde** : les clichés sont sur le même disque. Si E: tombe en panne, ils disparaissent avec.

**Tests** :

- `test-emma.txt` supprimé, puis récupéré par emma elle-même depuis les versions précédentes du dossier Informatique (*Ouvrir*, puis copier) ;
- `procedure-vpn.txt` écrasé (« Version 2 - fichier abîmé par erreur »), puis remis dans la version du cliché de 11 h 49.

<p align="center">
  <img src="captures/49-vss-parametres.png" width="560" alt="Paramètres des clichés">
  &nbsp;
  <img src="captures/50-vss-cliche.png" width="320" alt="Cliché créé">
  <br><i>Limite 4 094 Mo et planification 7 h / 12 h du lundi au vendredi · cliché créé sur E:</i>
</p>

<p align="center">
  <img src="captures/51-versions-precedentes.png" width="340" alt="Versions précédentes">
  &nbsp;
  <img src="captures/52-restauration-procedure-vpn.png" width="520" alt="Fichier restauré">
  <br><i>Onglet Versions précédentes · procedure-vpn.txt revenu à sa version de 11 h 48</i>
</p>

### 4.17 GPO de sécurité

| GPO | Liée à | Paramètre | Effet |
|---|---|---|---|
| `U_Restrictions_Panneau_Config` | `Utilisateurs` | Configuration utilisateur → Modèles d'administration → Panneau de configuration → *Interdire l'accès au Panneau de configuration et à l'application Paramètres du PC* : **Activé** | Panneau de configuration et Paramètres bloqués |
| `C_Admins_Locaux_Serveurs` | `Serveurs` | Configuration ordinateur → Préférences → Utilisateurs et groupes locaux → *Administrateurs (intégré)*, action **Mettre à jour**, ajout de `LAB\DL_Serveurs_AdminLocal` | Les admins serveurs sont administrateurs locaux de chaque serveur |

**Exception pour l'IT** : dans l'onglet *Délégation* de `U_Restrictions_Panneau_Config` → *Avancé* → `GG_Informatique` en **Refuser « Appliquer la stratégie de groupe »**. Le helpdesk garde son panneau de configuration.

**Mettre à jour, et pas Remplacer** : la GPO ajoute le groupe sans retirer les membres existants (Administrateur, Admins du domaine). Les cases *Supprimer tous les membres* restent décochées.

**Pas sur les contrôleurs de domaine** : un DC n'a pas de groupes locaux. La GPO est liée à `Serveurs`, pas à `Domain Controllers`.

<p align="center">
  <img src="captures/53-gpo-panneau-config.png" width="440" alt="Paramètre panneau de configuration">
  &nbsp;
  <img src="captures/54-gpo-filtrage-refuser.png" width="330" alt="Refuser pour GG_Informatique">
  <br><i>Paramètre activé · GG_Informatique en Refuser « Appliquer la stratégie de groupe »</i>
</p>

<p align="center">
  <img src="captures/55-camille-panneau-bloque.png" width="440" alt="camille bloquée">
  &nbsp;
  <img src="captures/56-emma-panneau-ok.png" width="500" alt="emma OK">
  <br><i>camille.faure (Compta) : « Cette opération a été annulée en raison de restrictions » · emma.lambert (Informatique) : panneau ouvert</i>
</p>

<p align="center">
  <img src="captures/57-gpresult-camille-3-gpo.png" width="520" alt="gpresult camille">
  <br><i>gpresult /r de camille : les 3 GPO utilisateur sont appliquées</i>
</p>

<p align="center">
  <img src="captures/58-gpo-admins-locaux.png" width="330" alt="GPO admins locaux">
  &nbsp;
  <img src="captures/60-admins-locaux-fs01.png" width="400" alt="Administrateurs locaux de SRV-FS01">
  <br><i>Groupe local en Mettre à jour · résultat sur SRV-FS01 : DL_Serveurs_AdminLocal ajouté, les membres existants gardés</i>
</p>

<p align="center">
  <img src="captures/61-gpresult-fs01.png" width="520" alt="gpresult SRV-FS01">
  <br><i>net localgroup + gpresult /scope computer sur SRV-FS01 : C_Admins_Locaux_Serveurs appliquée</i>
</p>

### 4.18 Sauvegarde des GPO

```powershell
New-Item E:\Sauvegarde_GPO -ItemType Directory -Force
Backup-GPO -All -Path E:\Sauvegarde_GPO
Get-GPOReport -All -ReportType Html -Path E:\Sauvegarde_GPO\rapport-gpo.html
```

`Backup-GPO` permet de restaurer une GPO supprimée ou cassée (`Restore-GPO`). Le rapport HTML liste tous les paramètres de toutes les GPO sur une seule page.

Les 6 GPO du domaine sont sauvegardées : chacune dans un dossier nommé par son identifiant, plus le rapport `rapport-gpo.html`. En entreprise, ce dossier est ensuite copié hors du serveur : une sauvegarde sur le même disque disparaît avec lui.

<p align="center">
  <img src="captures/62-backup-gpo.png" width="460" alt="Backup-GPO">
  &nbsp;
  <img src="captures/63-sauvegarde-gpo-dossier.png" width="460" alt="Dossier Sauvegarde_GPO">
  <br><i>Backup-GPO -All : les 6 GPO sauvegardées · le dossier E:\Sauvegarde_GPO avec le rapport HTML</i>
</p>

## 5. Tests de recette

| Test | Commande / action | Résultat |
|---|---|---|
| Internet depuis pfSense | Console, option 7 → `8.8.8.8` | ✅ 0 % de perte |
| Bail DHCP sur le client | `ipconfig /all` | ✅ 10.0.10.100, DNS 10.0.10.10 |
| Joignabilité LDAP | `Test-NetConnection 10.0.10.10 -Port 389` | ✅ |
| Jonction au domaine | Propriétés système | ✅ « Bienvenue dans le domaine lab.local » |
| Ouverture de session domaine | `LAB\emma.lambert` sur PC-01 | ✅ authentifiée par `\\SRV-DC01` |
| Changement de mot de passe à la 1re connexion | Ouverture de session | ✅ |
| Jeton de groupes AGDLP | `whoami /groups \| findstr "GG_ DL_"` | ✅ GG_Informatique → DL_Commun_M, DL_Informatique_M, DL_Helpdesk_ResetMdp |
| GPO appliquées sur le DC | `gpresult /r /scope computer` | ✅ Default Domain Controllers Policy + Default Domain Policy |
| Dossiers visibles sur S: selon le service | Explorateur, une session par profil | ✅ voir tableau ci-dessous |
| Écriture dans son dossier de service | `New-Item S:\Compta\test.txt` (camille) | ✅ |
| Écriture à la racine du partage | `New-Item \\SRV-FS01\Entreprise\test.txt` | ✅ refusé |
| Ouverture d'un dossier d'un autre service | `dir \\SRV-FS01\Entreprise\Direction` (camille) | ✅ refusé, le dossier n'est même pas révélé |
| Lecture seule | Direction sur Compta, Externe sur Commun : lecture OK, création refusée | ✅ |
| Capacité de H: | Propriétés du lecteur | ✅ 1 Go (taille du quota, pas du disque) |
| Dépassement du quota | Fichier de 1,2 Go dans H: | ✅ « Espace insuffisant sur le disque » |
| Alerte à 85 % | Fichier de 900 Mo → observateur d'événements de SRV-FS01 | ✅ SRMSVC 12325 |
| GPO lecteurs | `gpresult /r` sur PC-01 | ✅ `U_Lecteur_S_Entreprise` appliquée |
| Interface pfSense depuis le rebond | `https://10.0.10.254` sur SRV-FS01 | ✅ page de connexion |
| Interface pfSense depuis un poste utilisateur ou le DC | `https://10.0.10.254` sur PC-01 et SRV-DC01 | ✅ pas de réponse |
| DNS et Internet toujours ouverts | `Test-NetConnection 10.0.10.254 -Port 53`, navigation | ✅ |
| Politique de mots de passe | `Get-ADDefaultDomainPasswordPolicy` | ✅ 12 caractères, complexité, 5 tentatives, 15 min |
| Verrouillage après 5 échecs | 5 mauvais mots de passe sur PC-01 | ✅ compte verrouillé, événement 4740 (appelant PC-01) |
| Déverrouillage et réinitialisation par le helpdesk | `emma.lambert` sur PC-01 avec RSAT | ✅ événements 4767 et 4724 à son nom |
| Limites de la délégation | Supprimer un compte, réinitialiser un compte `adm.*` | ✅ refusé |
| Fichier supprimé récupéré par l'utilisateur | Versions précédentes du dossier Informatique | ✅ |
| Fichier écrasé restauré | `procedure-vpn.txt` remis à la version du cliché | ✅ |
| Panneau de configuration bloqué | camille.faure | ✅ « annulée en raison de restrictions » |
| Exception IT | emma.lambert | ✅ panneau ouvert |
| Administrateurs locaux des serveurs | `net localgroup Administrateurs` sur SRV-FS01 | ✅ `LAB\DL_Serveurs_AdminLocal` présent |
| GPO ordinateur appliquée | `gpresult /r /scope computer` sur SRV-FS01 | ✅ `C_Admins_Locaux_Serveurs` |
| Sauvegarde des GPO | `Backup-GPO -All -Path E:\Sauvegarde_GPO` | ✅ 6 GPO sauvegardées + rapport HTML |

<p align="center">
  <img src="https://github.com/user-attachments/assets/7ac85957-bfa8-4d4a-9529-522eadc24ad8" width="650" alt="Groupes de l'utilisateur emma.lambert">
  <br><i>Session d'emma.lambert : elle hérite des droits DL via son groupe GG_Informatique</i>
</p>

### Ce que chaque service voit sur S:

| Profil | Utilisateur testé | Commun | Compta | Direction | Informatique | Production |
|---|---|---|---|---|---|---|
| Compta | camille.faure | ✏️ | ✏️ | — | — | — |
| Direction | claire.martin | ✏️ | 👁️ | ✏️ | — | 👁️ |
| Production | lucas.petit | ✏️ | — | — | — | ✏️ |
| Externe | hugo.perrin | 👁️ | — | — | — | — |
| IT (`adm.*`) | adm.marc.fontaine | 🔧 | 🔧 | 🔧 | 🔧 | 🔧 |

✏️ modification · 👁️ lecture · 🔧 contrôle total · — dossier invisible (ABE)

<p align="center">
  <img src="captures/10-s-production-lucas.png" width="290" alt="S: vu par lucas.petit (Production)">
  <img src="captures/11-s-direction-claire.png" width="290" alt="S: vu par claire.martin (Direction)">
  <img src="captures/12-s-externe-hugo.png" width="290" alt="S: vu par hugo.perrin (Externe)">
  <br><i>Même PC, même lecteur S:, trois contenus différents : Production, Direction, Externe</i>
</p>

<p align="center">
  <img src="captures/13-tests-camille.png" width="600" alt="Tests d'accès de camille.faure">
  <br><i>camille.faure : écriture dans Compta OK, racine refusée, Direction introuvable</i>
</p>

<p align="center">
  <img src="captures/15-externe-lecture-seule.png" width="600" alt="Externe en lecture seule">
  <br><i>hugo.perrin (Externe) : lecture de Commun, création refusée</i>
</p>

<p align="center">
  <img src="captures/19-h-capacite-1go.png" height="280" alt="H: affiche 1 Go">
  &nbsp;
  <img src="captures/20-quota-depasse.png" width="520" alt="Quota dépassé">
  <br><i>H: vu comme un disque de 1 Go · écriture bloquée au-delà du quota</i>
</p>

<p align="center">
  <img src="captures/21-evenement-12325.png" width="750" alt="Événement 12325 SRMSVC">
  <br><i>Alerte FSRM à 85 % dans le journal Application de SRV-FS01</i>
</p>

<p align="center">
  <img src="captures/24-gpresult-camille.png" width="480" alt="gpresult de camille.faure">
  <br><i>gpresult /r : la GPO de lecteur est appliquée, et le jeton montre la chaîne GG_Compta → DL_Compta_M / DL_Commun_M</i>
</p>

## Scénarios support rencontrés

| Ticket | Diagnostic | Résolution |
|---|---|---|
| « Je ne peux pas enregistrer dans le dossier Compta » | `Get-ADGroupMember DL_Compta_M -Recursive` : l'utilisateur n'y est pas, il n'est qu'en lecture via `DL_Compta_L` | Fonctionnement normal. Si le besoin est validé par le responsable : ajout au bon groupe GG, jamais de droit direct sur le dossier |
| « Le disque est plein, je ne peux plus enregistrer » | FSRM → Quotas : dossier de l'utilisateur à 100 %, alors que le serveur a de la place | Tri avec l'utilisateur, ou quota augmenté après validation |
| « Votre compte possède une limitation horaire d'utilisation » | Onglet Compte → Horaires d'accès : lundi-vendredi 5 h-20 h, tentative un samedi | Horaires élargis après accord du responsable |
| « Le compte de l'utilisateur a expiré » (prestataire) | Onglet Compte → Date d'expiration dépassée | Nouvelle date de fin après validation du responsable du contrat. Jamais « Jamais » sur un compte externe |
| « Je n'ai toujours pas accès » juste après un ajout dans un groupe | Les groupes ne sont chargés qu'à l'ouverture de session (`whoami /groups`) | Déconnexion / reconnexion |
| « Mon compte est verrouillé » | Observateur d'événements du DC, journal Sécurité, filtre **4740** : compte et poste d'origine des tentatives | Déverrouillage par le helpdesk (4767). Si le poste d'origine n'est pas celui de l'utilisateur : ancien mot de passe enregistré quelque part, ou tentative suspecte à signaler |
| « J'ai oublié mon mot de passe » | Identité de l'utilisateur vérifiée avant toute action | Réinitialisation avec *L'utilisateur doit changer le mot de passe à la prochaine ouverture de session* : le technicien ne connaît jamais le mot de passe définitif |
| « J'ai supprimé / écrasé un fichier » | Heure de la dernière bonne version, clichés disponibles dans *Versions précédentes* | L'utilisateur restaure lui-même, ou le technicien le fait depuis le serveur. Au-delà des clichés : sauvegarde |
| « Je n'arrive pas à ouvrir le panneau de configuration » | `gpresult /r` : `U_Restrictions_Panneau_Config` appliquée | Fonctionnement voulu. Le besoin (imprimante, réseau…) est traité par le support |

<p align="center">
  <img src="captures/14-acces-refuse-explorateur.png" height="170" alt="Accès au dossier de destination refusé">
  &nbsp;
  <img src="captures/26-limitation-horaire.png" height="170" alt="Limitation horaire">
  &nbsp;
  <img src="captures/27-compte-expire.png" height="170" alt="Compte expiré">
  <br><i>Ce que voit l'utilisateur : accès refusé · limitation horaire · compte expiré</i>
</p>

## 6. Problèmes rencontrés

| Symptôme | Cause | Solution |
|---|---|---|
| Impossible d'utiliser 10.0.10.0/24 pour le LAN | Le NAT VMware (VMnet8) occupait déjà ce sous-réseau | VMnet8 déplacé en 192.168.100.0/24 |
| L'installeur pfSense ne trouvait pas Internet | Interfaces WAN/LAN inversées (em0/em1) | Diagnostic avec une seule carte réseau, puis réaffectation |
| Toujours pas d'Internet avec une seule carte | Passerelle NAT VMware en .254, à l'intérieur de la plage DHCP (.128 à .254) | Passerelle en .2, plage DHCP .128 à .253, redémarrage des services VMware |
| Risque de plantage de l'installeur | VM créée avec 256 Mo de RAM | Passée à 2 Go |
| LAN absent au démarrage de pfSense (seul le WAN affiché, em1 « down ») | Installation faite avec une seule carte (phase de diagnostic), LAN jamais assigné | Console option 1 (WAN em0 / LAN em1), puis option 2 : LAN 10.0.10.254/24 sans DHCP |
| Contrôleur de domaine rangé dans `Serveurs\Fichiers` | Objet déplacé hors de l'OU Domain Controllers → plus de *Default Domain Controllers Policy* | `Get-ADComputer SRV-DC01 \| Move-ADObject -TargetPath "OU=Domain Controllers,DC=lab,DC=local"` puis `gpupdate /force` |
| « Impossible de supprimer SRV-DC01 : objet non trouvé » dans la console AD | Console non rafraîchie après le `Move-ADObject` : l'objet affiché n'existait plus à cet endroit | F5 dans la console. Un DC mal rangé se **déplace**, il ne se supprime jamais |
| `New-NetIPAddress` en erreur lors du passage DHCP → IP fixe | Adresse et passerelle reçues du DHCP encore présentes | `Set-NetIPInterface -Dhcp Disabled`, puis suppression de l'ancienne adresse et de la route par défaut |
| `nslookup` affiche « Serveur : UnKnown » | Pas de zone de recherche inversée, donc pas de PTR pour le DC | Zone 10.0.10.in-addr.arpa + PTR, `ipconfig /registerdns` sur les serveurs |
| Lecture possible dans tous les dossiers de service | « Utilisateurs authentifiés » ajouté à la racine avec la portée par défaut : la lecture descendait dans les sous-dossiers | Portée limitée à *Ce dossier seulement* |
| Admin bloqué par « Vous devez disposer d'autorisations » sur un sous-dossier, et compte nominatif ajouté dans l'ACL | L'UAC filtre le groupe Administrateurs dans l'explorateur ; le bouton *Continuer* ajoute le compte connecté en contrôle total | Groupe IT `DL_Entreprise_CT` / `DL_Perso_CT` sur les racines (non filtré par l'UAC), entrée nominative supprimée, ne jamais cliquer sur *Continuer* |
| Nouveau groupe IT absent de la session (`whoami /groups`) | Session ouverte avant la création du groupe | Déconnexion / reconnexion |
| « Compte inconnu S-1-5-21-… » dans une ACL | Groupe supprimé de l'AD, son SID ne correspond plus à rien. Un groupe recréé avec le même nom a un autre SID | Suppression de l'entrée orpheline, nouveau groupe ajouté |
| Quota de 1 Go partagé par tous les utilisateurs | Quota créé « sur le chemin d'accès » au lieu de « appliquer automatiquement aux sous-dossiers » | Quota supprimé et recréé en automatique → `E:\Perso\*` |
| Utilisateur en contrôle total sur son dossier perso | Comportement par défaut de la console AD | Script de correction en Modification |
| « Le dossier de base n'a pas été créé car il existe déjà » | La console AD ne modifie jamais un dossier existant | Normal : vérifier à la main les droits du dossier existant |
| `dir` sur un dossier interdit répond « n'existe pas » au lieu de « accès refusé » | Sans aucun droit, PowerShell ne peut même pas lire les propriétés du dossier | Comportement attendu : l'accès est bloqué et l'existence du dossier n'est pas révélée |
| Plus aucun accès à l'interface pfSense, même depuis le rebond | Règle Block placée **au-dessus** de la règle Pass : pfSense s'arrête à la première règle qui correspond | Règle Pass `ADMIN_HOSTS` déplacée au-dessus de la règle Block |
| Interface pfSense toujours inaccessible depuis SRV-FS01 après correction | `10.0.10.254` tapé sans `https://` : le navigateur passait par le port 80, bloqué | `https://10.0.10.254`. Diagnostic : `Test-NetConnection 10.0.10.254 -Port 443` → `True` |
| Commandes difficiles à taper dans la console pfSense | Clavier QWERTY dans la console de la VM | Commandes simples sans pipe : `grep 443 /tmp/rules.debug`, `pfctl -t ADMIN_HOSTS -T show` |
| `Get-ADDefaultDomainPasswordPolicy` affiche encore l'ancienne politique | `Invoke-GPUpdate` applique la GPO avec un délai aléatoire (jusqu'à 10 min) | `Invoke-GPUpdate -Computer SRV-DC01 -Force -RandomDelayInMinutes 0` |
| Premier déverrouillage fait avec `LAB\Administrateur` | Compte partagé : l'événement 4767 indique « Administrateur », pas le nom du technicien | Toujours un compte nominatif (`adm.*` ou compte helpdesk délégué) : chaque action est attribuée à une personne |
| `lusrmgr.msc` : « ce composant ne peut pas être utilisé sur un contrôleur de domaine » | Test lancé sur SRV-DC01 : un DC n'a pas de groupes locaux | Test refait sur SRV-FS01. C'est aussi pour ça que la GPO n'est pas liée aux Domain Controllers |

<p align="center">
  <img src="captures/25-uac-continuer.png" width="650" alt="Message UAC avec bouton Continuer">
  <br><i>Le piège : cliquer sur « Continuer » ajoute le compte de l'admin directement dans les droits du dossier</i>
</p>

<p align="center">
  <img src="captures/31-pfsense-regles-mauvais-ordre.png" width="560" alt="Règles dans le mauvais ordre">
  &nbsp;
  <img src="captures/40-evenement-4767-administrateur.png" width="380" alt="Déverrouillage par Administrateur">
  <br><i>Règle Block au-dessus de la règle Pass : plus personne n'accède à pfSense · déverrouillage fait avec LAB\Administrateur, impossible de savoir qui a agi</i>
</p>

<p align="center">
  <img src="captures/59-lusrmgr-dc-impossible.png" width="560" alt="lusrmgr sur un DC">
  <br><i>Pas de groupes locaux sur un contrôleur de domaine</i>
</p>

## 7. Ce que j'ai appris

- **Isoler les problèmes réseau un par un** : retirer une carte, tester, puis remettre. C'est plus rapide que de tout modifier d'un coup.
- **Une plage DHCP ne doit jamais contenir l'adresse de la passerelle.**
- **AGDLP** : on ne donne jamais de droits à un utilisateur. On ajoute la personne à son groupe de service, et l'accès suit. Un départ ou une arrivée se gère en une seule action.
- **Séparer compte de travail et compte d'administration** limite les dégâts en cas de compromission d'une session utilisateur.
- **Le DC reste dans l'OU Domain Controllers** : la déplacer lui fait perdre sa stratégie de sécurité.
- **Rafraîchir la console AD (F5)** après une modification faite en PowerShell, avant toute autre action.
- **Les données vont sur un serveur de fichiers dédié**, jamais sur le contrôleur de domaine.
- **Partage ouvert, sécurité en NTFS** : les droits se gèrent à un seul endroit.
- **La portée d'un droit compte autant que le droit lui-même** : « ce dossier seulement » fait toute la différence à la racine.
- **L'ABE cache, le NTFS protège** : l'ABE n'est pas une sécurité, c'est du confort et de la discrétion.
- **Modification suffit aux utilisateurs** ; le contrôle total donne le droit de changer les permissions, il reste à l'IT.
- **Les groupes sont lus à l'ouverture de session** : après un ajout dans un groupe, il faut se reconnecter.
- **Les droits sont enregistrés par SID**, pas par nom : on peut renommer un groupe sans rien casser, mais un groupe supprimé puis recréé perd tous ses accès.
- **Simuler avant de supprimer** (`-WhatIf`) et **vérifier les membres d'un groupe** avant de le supprimer.
- **Faire une fois à la main, puis automatiser** : Compta en graphique, les autres dossiers par script, et un contrôle par script à la fin.
- **Pare-feu : la première règle qui correspond gagne.** Les exceptions (Pass) passent avant les interdictions (Block).
- **On filtre l'administration par poste** : un compte admin volé ne suffit pas s'il faut aussi être sur le poste d'administration.
- **La politique de mots de passe se règle au niveau du domaine** (Default Domain Policy), pas sur une OU.
- **L'événement 4740 donne le poste d'origine** d'un verrouillage : c'est le premier réflexe face à un compte qui se verrouille tout seul.
- **Déléguer plutôt que donner les droits admin** : le helpdesk fait le travail courant, avec une trace à son nom, sans pouvoir toucher aux comptes sensibles.
- **Compte nominatif pour chaque action** : avec `Administrateur`, le journal ne dit pas qui a agi.
- **Les clichés instantanés ne sont pas une sauvegarde** : ils dépannent vite, mais ils sont sur le même disque.
- **Refuser « Appliquer la stratégie »** pour exclure un groupe d'une GPO, plutôt que de créer une OU à part.
- **Groupe local en « Mettre à jour »** : on ajoute sans casser ce qui existe.

## Prochaines étapes

- [x] Assistant web pfSense (hostname, domaine, fuseau, mot de passe admin) et mise à jour en 2.9.2
- [x] Interface pfSense accessible uniquement depuis le poste d'administration SRV-FS01
- [x] Serveur de fichiers dédié SRV-FS01, partages par service avec droits NTFS AGDLP et énumération basée sur l'accès
- [x] Dossiers personnels H: avec quota FSRM et alerte
- [x] GPO de lecteurs réseau (S: et libellé de H:)
- [x] Politique de mots de passe et de verrouillage
- [x] GPO : blocage du panneau de configuration, sauf pour l'IT
- [x] GPO : `DL_Serveurs_AdminLocal` dans les Administrateurs locaux des serveurs
- [x] Clichés instantanés sur E: (scénario « j'ai supprimé un fichier par erreur »)
- [x] Délégation helpdesk : réinitialisation et déverrouillage des comptes par le groupe Informatique, sans droits admin
- [x] Scénarios support documentés
- [x] Sauvegarde des GPO (`Backup-GPO`) et rapport HTML
- [ ] Amélioration possible : audit de la création de processus (événement 4688) pour savoir qui tente d'ouvrir le panneau de configuration
