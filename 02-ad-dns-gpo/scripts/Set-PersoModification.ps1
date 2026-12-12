<#
.SYNOPSIS
    Repasse chaque utilisateur en "Modification" sur son dossier personnel.

.DESCRIPTION
    Quand la console AD cree un dossier de base (onglet Profil -> Connecter H:),
    elle donne le controle total a l'utilisateur et ajoute Administrateurs en double.
    Ce script, lance sur le serveur de fichiers (PowerShell en administrateur) :
      1. supprime les droits non herites poses par la console AD ;
      2. remet l'utilisateur en Modification (nom du dossier = nom du compte).
    Les droits herites de E:\Perso (Administrateurs, Systeme, DL_Perso_CT) ne sont pas touches.
    Le script peut etre relance sans risque.

.NOTES
    Lab 02 - homelab Stev-J. Domaine lab.local (NetBIOS LAB).
#>

$racine    = "E:\Perso"
$domaine   = "LAB"
$tout      = [System.Security.AccessControl.InheritanceFlags]"ContainerInherit, ObjectInherit"
$propag    = [System.Security.AccessControl.PropagationFlags]::None
$autoriser = [System.Security.AccessControl.AccessControlType]::Allow

foreach ($dossier in Get-ChildItem $racine -Directory) {
    $acl = Get-Acl $dossier.FullName

    # 1. Supprime les droits poses par la console AD (utilisateur en CT + Administrateurs en double)
    $acl.Access | Where-Object { -not $_.IsInherited } | ForEach-Object { $acl.RemoveAccessRule($_) | Out-Null }

    # 2. Remet l'utilisateur en Modification
    $regle = New-Object System.Security.AccessControl.FileSystemAccessRule("$domaine\$($dossier.Name)", "Modify", $tout, $propag, $autoriser)
    $acl.AddAccessRule($regle)

    Set-Acl -Path $dossier.FullName -AclObject $acl
    "$($dossier.Name) : corrige"
}

# Controle : une seule entree non heritee par dossier, l'utilisateur en Modify
Get-ChildItem $racine -Directory | ForEach-Object {
    "--- $($_.Name) ---"
    (Get-Acl $_.FullName).Access | Where-Object { -not $_.IsInherited } | Format-Table IdentityReference, FileSystemRights -AutoSize
}
