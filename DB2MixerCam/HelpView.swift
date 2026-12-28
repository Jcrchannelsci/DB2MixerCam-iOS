import Foundation

/// Texte d'aide de DB2MixerCam 1.1.0 (iOS), équivalent iOS de l'aide Android.
let helpText: String = """
DB2MixerCam 1.1.0 — version iPhone / iPad (iOS 16 ou plus, testée pour iPhone XR).

NOUVEAUTÉS 1.1.0
• Anti-taches violettes (UV) : un filtre graphique (Core Image) toujours actif neutralise les reflets pourpres très lumineux des projecteurs, néons et LED, sans passer par le processeur.
• Orientation et miroir : par défaut l'image est À L'ENDROIT et NON inversée (un objet à droite reste à droite, les écritures et les nombres filmés sont lisibles). La rotation suit automatiquement le sens du téléphone (paysage gauche ou droit). Bouton « Cadrage » : Automatique (recommandé), Retourner l'image 180°, Rotation +90° / +270° (secours), « Image en miroir gauche ↔ droite » (décochée par défaut : effet glace), « Retourner haut ↔ bas ». Le bouton « Miroir » de la barre du haut transforme l'image en miroir ou revient à l'image normale. Réglages immédiats, même pendant un enregistrement.
• PIP (Picture-in-Picture) effectif : bouton « PIP ». Activer le PIP, choisir la source à incruster : Image fixe (PNG / JPEG / HEIC, transparence PNG conservée) OU Vidéo muette lue en boucle, puis la position (haut-droite, haut-gauche, bas-gauche, bas-droite) et la taille (15 à 50 % de la largeur). L'incrustation apparaît dans l'aperçu, les photos et les vidéos enregistrées. La vidéo PIP ne remplace pas le micro.
• Télécommande intégrée (port 8088) : bouton « Réseau / PC ». La page tablette s'ouvre dans le navigateur d'un autre appareil connecté au même Wi-Fi privé : http://ADRESSE_IP_DE_L_IPHONE:8088 avec le code affiché. Commandes : Avant / Arrière, Photo, Filmer / Arrêter, Zoom ×1 / ×2 / + / −, Torche, PIP (basculer), Source image, Source vidéo, Coin suivant, Taille suivante, Miroir gauche/droite, Miroir haut/bas, Rotation suivante, Auto sans miroir, Actualiser. Aucune clé de diffusion ne quitte l'iPhone. Ne pas exposer ce port à Internet.
• Photo : bouton « Photo » (ou télécommande) : enregistre dans l'application Photos l'image traitée (anti-UV, cadrage, PIP).
• Vidéo locale : bouton « Filmer » : enregistre un fichier MP4 (H.264 720p + son AAC du micro) dans l'application Photos, avec le filtre, le cadrage et le PIP incrustés. « Stop vidéo » termine et enregistre.
• Zoom : curseur ×1 à ×5 (selon la caméra). « Torche » : lampe arrière si disponible.

LIMITES DE CETTE VERSION iOS
• Le direct RTMP / SRT vers DB2MixerLive ou les plateformes (présent dans la version Android via SRT/USB/RTMP) n'est pas inclus : iOS ne propose pas SRT nativement et l'envoi RTMP nécessite une bibliothèque supplémentaire (par exemple HaishinKit, à ajouter sur Mac). Cette version enregistre localement dans Photos.
• Aucune correction ne peut garantir toutes les couleurs : le filtre anti-UV et les réglages sont à vérifier sur votre scène et votre éclairage.

INSTALLATION SUR IPHONE XR
• Compiler le projet Xcode sur un Mac (Xcode 15 ou plus), choisir l'iPhone XR branché, renseigner votre Apple ID dans Signing & Capabilities puis Lancer. Ou générer un IPA non signé et l'installer avec Sideloadly / AltStore sur Windows avec votre Apple ID (gratuit : à renouveler tous les 7 jours).
• À la première ouverture : accepter Caméra, Microphone et l'ajout dans Photos. L'application est en paysage (comme la régie DB2MixerCam Android).

JCR Channel 1 Live — Prophète Gréhoua Bolo Daniel — bolodaniel@jcrchannel1live.com — WhatsApp +2250143774381 — Bouaké, Côte-d'Ivoire — 28 12 2026
"""
