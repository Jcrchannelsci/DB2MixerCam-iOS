import Foundation

/// Page HTML de la télécommande tablette (même principe que TabletPage.java sur Android) : sans JavaScript, formulaires POST.
enum TabletPage {

    static func esc(_ s: String) -> String {
        return s
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    private static func form(_ token: String, _ cmd: String, _ label: String, _ css: String) -> String {
        return "<form method=\"post\" action=\"/cmd\" class=\"command\"><input type=\"hidden\" name=\"code\" value=\"\(esc(token))\"><input type=\"hidden\" name=\"cmd\" value=\"\(esc(cmd))\"><button class=\"\(css)\">\(esc(label))</button></form>"
    }

    static func render(auth: Bool, token: String, summary: String, battery: String, message: String) -> String {
        var b = """
        <!doctype html><html lang="fr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>DB2MixerCam — Console tablette</title><style>
        *{box-sizing:border-box}body{margin:0;background:#081321;color:#edf4ff;font-family:Arial,sans-serif;line-height:1.55}main{max-width:1160px;margin:0 auto;padding:24px}
        header{display:flex;align-items:center;justify-content:space-between;gap:20px;border-bottom:1px solid #2e435b;padding-bottom:18px}.eyebrow{color:#59d4d5;letter-spacing:2px;font-size:12px;font-weight:700}
        h1{margin:5px 0;font-size:30px;line-height:1.2}h2{font-size:19px;margin-top:0}.badge{background:#173047;border:1px solid #426681;border-radius:24px;padding:9px 15px;font-size:13px}
        .grid{display:grid;grid-template-columns:1.5fr 1fr;gap:20px;margin-top:20px}.panel{background:#102237;border:1px solid #2e435b;border-radius:18px;padding:20px}
        .status{background:#0a1829;padding:14px;border-left:4px solid #59d4d5;border-radius:8px;overflow-wrap:anywhere}.sub{color:#aec1d8;font-size:14px}p{margin:10px 0 16px}
        .buttons{display:grid;grid-template-columns:1fr 1fr;gap:12px}.command{margin:0}button{width:100%;border:1px solid #54758e;border-radius:12px;padding:16px 12px;color:white;background:#234660;font-size:16px;font-weight:bold;cursor:pointer;min-height:56px}
        .primary{background:#096c6b;border-color:#48b6b5}.danger{background:#5e2432;border-color:#b76a7b}.quiet{background:#163047}
        input[type=password]{width:100%;background:#081321;border:1px solid #6688a4;color:white;border-radius:10px;padding:16px;font-size:22px;letter-spacing:3px;margin:12px 0}
        .notice{border:1px solid #4d6178;border-radius:12px;padding:14px;color:#c6d7e9;margin-top:16px;font-size:14px}footer{color:#8fa6c1;font-size:13px;margin-top:20px}
        .login{max-width:500px;margin:35px auto}.stamp{display:block;color:#9fb5cf;font-size:12px;margin-top:8px}
        @media(max-width:760px){main{padding:16px}.grid{grid-template-columns:1fr}header{align-items:flex-start;flex-direction:column}h1{font-size:26px}.panel{padding:16px}}
        </style></head><body><main><header><div><div class="eyebrow">JCR TV • CAMÉRA CONNECTÉE</div><h1>DB2MixerCam</h1><div class="sub">Console tablette • version 1.1.0 (iOS)</div></div><div class="badge">Contrôle local • réseau Wi-Fi privé</div></header>
        """
        if !auth {
            b += "<section class=\"panel login\"><h2>Associer la tablette</h2><p class=\"sub\">Sur l'iPhone : bouton Réseau / PC → Télécommande DB2MixerCam. Saisir son code ci-dessous.</p><form method=\"post\" action=\"/cmd\"><label for=\"code\">Code d’association</label><input id=\"code\" type=\"password\" name=\"code\" autocomplete=\"off\" minlength=\"8\" maxlength=\"8\" required><input type=\"hidden\" name=\"cmd\" value=\"refresh\"><button class=\"primary\">Ouvrir la console</button></form><div class=\"notice\">\(esc(message))</div></section>"
        } else {
            b += "<div class=\"grid\"><section class=\"panel\"><h2>Caméra &amp; enregistrement</h2><div class=\"status\">\(esc(summary))<span class=\"stamp\">État lu au dernier chargement — utiliser Actualiser</span></div><p class=\"sub\">\(esc(message))</p><div class=\"buttons\">"
            b += form(token, "camera", "Avant / Arrière", "primary")
            b += form(token, "record", "Filmer / Arrêter vidéo", "quiet")
            b += form(token, "photo", "Photo", "primary")
            b += form(token, "stop", "Arrêter l'enregistrement", "danger")
            b += form(token, "zoom1", "Zoom ×1", "quiet")
            b += form(token, "zoom2", "Zoom ×2", "quiet")
            b += form(token, "zoomin", "Zoom +", "quiet")
            b += form(token, "zoomout", "Zoom −", "quiet")
            b += form(token, "torch", "Torche on / off", "quiet")
            b += "</div><div class=\"notice\">Version iOS : la photo et la vidéo sont enregistrées dans l'application Photos de l'iPhone. Le direct RTMP / SRT n'est pas inclus dans cette version.</div></section><aside class=\"panel\"><h2>Énergie &amp; image</h2><div class=\"status\">\(esc(battery))</div><h2 style=\"margin-top:22px\">Incrustation PIP &amp; cadrage</h2><p class=\"sub\">L'image ou la vidéo à incruster se choisit sur l'iPhone (bouton PIP). La vidéo PIP est muette et jouée en boucle.</p><div class=\"buttons\">"
            b += form(token, "pip", "PIP on / off", "primary")
            b += form(token, "pipimg", "Source image", "quiet")
            b += form(token, "pipvid", "Source vidéo", "quiet")
            b += form(token, "pippos", "Coin suivant", "quiet")
            b += form(token, "pipsize", "Taille suivante", "quiet")
            b += form(token, "mirror", "Miroir gauche/droite", "quiet")
            b += form(token, "mirrorv", "Miroir haut/bas", "quiet")
            b += form(token, "rotate", "Rotation suivante", "quiet")
            b += form(token, "orientauto", "Auto sans miroir", "quiet")
            b += form(token, "refresh", "Actualiser l'état", "quiet")
            b += "</div><div class=\"notice\">Par défaut : image à l'endroit et sans miroir (objet à droite reste à droite, écritures lisibles). « Rotation suivante » passe de Automatique à 180°, +90°, +270° puis revient à Automatique. « Auto sans miroir » rétablit le cadrage normal.</div></aside></div>"
        }
        b += "<footer>Cette console pilote DB2MixerCam (iPhone), pas DB2MixerLive Windows. Ne pas exposer son port à Internet. Désactiver la télécommande après usage. Aucun aperçu vidéo n'est renvoyé à la tablette.</footer></main></body></html>"
        return b
    }
}
