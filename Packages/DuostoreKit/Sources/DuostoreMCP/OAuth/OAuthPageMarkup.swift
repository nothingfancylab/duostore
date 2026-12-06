/// The markup of the sign-in pages: one centred card with the Duostore mark, a title and a sentence. Everything
/// is in the page itself: the mark is drawn as inline SVG and the style is inline, so nothing is loaded.
enum OAuthPageMarkup {
    /// `waits` adds the moving bar and the three steps of a sign-in that waits for the person's answer.
    static func html(title: String, text: String, waits: Bool, refresh: String?) -> String {
        let meta = refresh.map { #"<meta http-equiv="refresh" content="0;url=\#($0)">"# } ?? ""
        let body = waits ? progress + steps : ""
        return """
        <!DOCTYPE html>
        <html lang="en"><head><meta charset="utf-8">\(meta)
        <meta name="viewport" content="width=device-width,initial-scale=1"><title>\(title)</title>
        <style>\(style)</style></head>
        <body><main>
        <div class="brand">\(mark)<span>Duostore</span></div>
        <h1>\(title)</h1><p>\(text)</p>\(body)
        <p class="foot">This page is served by Duostore on this Mac. Nothing here leaves it.</p>
        </main></body></html>
        """
    }

    /// The app icon's drawing: two overlapping rounded tiles on a dark plate.
    private static let mark = """
    <svg viewBox="100 100 824 824" width="44" height="44" role="img" aria-label="Duostore">
    <defs><linearGradient id="p" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#1C2026"/>
    <stop offset="1" stop-color="#0B0D0F"/></linearGradient>
    <linearGradient id="l" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#BEF264"/>
    <stop offset="1" stop-color="#A3E635"/></linearGradient></defs>
    <rect x="103" y="103" width="818" height="818" rx="183" fill="url(#p)" stroke="#2E343D" stroke-width="6"/>
    <rect x="262" y="232" width="360" height="360" rx="84" fill="#F8FAFC" fill-opacity=".9"/>
    <rect x="402" y="432" width="360" height="360" rx="84" fill="url(#l)"/></svg>
    """

    private static let progress = #"<div class="bar" role="presentation"><i></i></div>"#

    private static let steps = """
    <ol><li>Switch to the Duostore window.</li>
    <li>Check the client’s name, then choose Allow or Deny.</li>
    <li>This page continues by itself.</li></ol>
    """

    private static let style = """
    *{box-sizing:border-box}
    body{margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;padding:24px;
    background:#0B0D0F;color:#E6E8EB;font:15px/1.5 -apple-system,BlinkMacSystemFont,sans-serif}
    main{width:100%;max-width:440px;padding:32px;background:#14171B;border:1px solid #2E343D;border-radius:16px}
    .brand{display:flex;align-items:center;gap:12px;margin-bottom:24px;font-size:17px;font-weight:600}
    h1{margin:0 0 8px;font-size:22px;line-height:1.25;font-weight:600}
    p{margin:0;color:#A7ADB5}
    .bar{height:4px;margin:24px 0;background:#23282F;border-radius:2px;overflow:hidden}
    .bar i{display:block;width:40%;height:100%;background:#A3E635;border-radius:2px;
    animation:slide 1.4s ease-in-out infinite alternate}
    @keyframes slide{from{transform:translateX(-20%)}to{transform:translateX(170%)}}
    @media (prefers-reduced-motion:reduce){.bar i{animation:none;width:100%}}
    ol{margin:0;padding-left:20px;color:#E6E8EB}li{margin:4px 0}
    .foot{margin-top:24px;padding-top:16px;border-top:1px solid #23282F;font-size:13px;color:#7D848D}
    """
}
