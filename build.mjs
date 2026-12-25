// Builds the website into ./public.  Fill in details.json, then run: node build.mjs
import { readFileSync, writeFileSync, mkdirSync, rmSync, cpSync } from 'node:fs'
const here = new URL('.', import.meta.url)
const d = JSON.parse(readFileSync(new URL('details.json', here)))
const out = new URL('public/', here)
const missing = ['domain', 'supportEmail', 'grievanceOfficer', 'grievanceEmail', 'playStoreUrl'].filter((k) => !d[k])

const blank = (what) => `<mark>${what} – to be added</mark>`
const mail = (v, what) => (v ? `<a href="mailto:${v}">${v}</a>` : blank(what))
const email = mail(d.supportEmail, 'Support email')
const phones = d.phones.map((p) => `<a href="tel:+91${p.replace(/\D/g, '')}">${p}</a>`).join('<br>')
const address = `<address>Minute 2 Minute Short News (M2M)<br>${d.company}<br>${d.address.join('<br>')}</address>`
const officer = `${d.grievanceOfficer || `Grievance Officer, ${d.company}`}<br>${mail(d.grievanceEmail, 'Email')}`
const play = d.playStoreUrl ? `<a class="btn" href="${d.playStoreUrl}">Get it on Google Play</a>` : `<span class="btn">Coming soon on Google Play</span>`

// An app screen inside an iPhone: metal rim, side buttons, black bezel, Dynamic Island, glass shine
const iphone = (img, w, h, alt, label, cls) => `<button class="iphone ${cls}" aria-label="${label}"><i class="keys"></i><span class="bezel"><span class="screen"><img src="img/${img}" width="${w}" height="${h}" alt="${alt}"><i class="island"></i><i class="bar"></i><i class="shine"></i></span></span></button>`

// A moving strip. The second copy only fills the loop, so screen readers skip it. Hover, tap or focus pauses it.
const strip = (label, items, cls = '') => {
  const row = (extra) => `<ul${extra}>${items.map((i) => `<li>${i}</li>`).join('')}</ul>`
  return `<div class="strip ${cls}" role="group" tabindex="0" aria-label="${label}"><div class="belt">${row('')}${row(' aria-hidden="true"')}</div></div>`
}
const te = (t) => `<span lang="te">${t}</span>`
// The categories readers see in the app, named as in the app
const categories = [['రాజకీయాలు', 'Politics'], ['సినిమాలు', 'Movies'], ['క్రీడలు', 'Sports'], ['వ్యాపారం', 'Business'], ['తెలంగాణ', 'Telangana'], ['ఆంధ్రప్రదేశ్', 'Andhra Pradesh'], ['వాతావరణం', 'Weather'], ['తెలంగాణ ఎక్సైజ్ శాఖ', 'Excise Department'], ['తెలంగాణ రెవెన్యూ శాఖ', 'Revenue Department'], ['తెలంగాణ పోలీస్ శాఖ', 'Police Department'], ['రియల్ ఎస్టేట్', 'Real Estate'], ['ఉద్యోగ అవకాశాలు', 'Job Opportunities']]
// District names as spelled in the app's own list
const telangana = 'ఆదిలాబాద్,భద్రాద్రి కొత్తగూడెం,హనుమకొండ,హైదరాబాద్,జగిత్యాల,జనగామ,జయశంకర్ భూపాలపల్లి,జోగులాంబ గద్వాల,కామారెడ్డి,కరీంనగర్,ఖమ్మం,కుమురం భీం ఆసిఫాబాద్,మహబూబాబాద్,మహబూబ్‌నగర్,మంచిర్యాల,మెదక్,మేడ్చల్–మల్కాజిగిరి,ములుగు,నాగర్‌కర్నూల్,నల్గొండ,నారాయణపేట,నిర్మల్,నిజామాబాద్,పెద్దపల్లి,రాజన్న సిరిసిల్ల,రంగారెడ్డి,సంగారెడ్డి,సిద్ధిపేట,సూర్యాపేట,వికారాబాద్,వనపర్తి,వరంగల్,యాదాద్రి భువనగిరి'.split(',')
const andhra = 'అల్లూరి సీతారామరాజు,అనకాపల్లి,అనంతపురం,అన్నమయ్య,బాపట్ల,చిత్తూరు,డాక్టర్ బి.ఆర్. అంబేద్కర్ కోనసీమ,తూర్పు గోదావరి,ఏలూరు,గుంటూరు,కాకినాడ,కృష్ణా,కర్నూలు,మార్కాపురం,నంద్యాల,ఎన్టీఆర్,పల్నాడు,పార్వతీపురం మన్యం,పోలవరం,ప్రకాశం,శ్రీ పొట్టి శ్రీరాములు నెల్లూరు,శ్రీ సత్యసాయి,శ్రీకాకుళం,తిరుపతి,విశాఖపట్నం,విజయనగరం,పశ్చిమ గోదావరి,వైఎస్సార్ కడప'.split(',')
const icon = (paths) => `<svg class="ico" viewBox="0 0 24 24" aria-hidden="true">${paths}</svg>`
const features = [
  ['<path d="M5 4h14v16H5z"/><path d="M8.5 8h7v4h-7zM8.5 15.5h7"/>', 'Short news', 'A photo, a headline and a few lines. One story fills one screen, and you swipe for the next.'],
  ['<path d="M4 6h16v12H4z"/><path d="m10.5 9.5 4 2.5-4 2.5z"/>', 'Video reels', 'News videos of up to 30 seconds, in their own Reels tab.'],
  ['<path d="M12 21s6.5-6 6.5-11a6.5 6.5 0 0 0-13 0c0 5 6.5 11 6.5 11z"/><circle cx="12" cy="10" r="2.3"/>', 'District news', 'Pick your state and district once. Change them whenever you like.'],
  ['<path d="M4 4h6.5v6.5H4zM13.5 4H20v6.5h-6.5zM4 13.5h6.5V20H4zM13.5 13.5H20V20h-6.5z"/>', 'Categories', 'Go straight to politics, movies, sports, business, jobs and more.'],
  ['<path d="M4 5h16v11h-9l-4 4v-4H4z"/><path d="M8 9h8M8 12h5"/>', 'Likes and comments', 'Sign in to like a story and join the conversation.'],
  ['<path d="M20 4 10.5 13.5M20 4l-6 16-3.5-6.5L4 10z"/>', 'WhatsApp share', 'Send a story to family and friends in one tap.'],
  ['<path d="M7 4h10v16l-5-4-5 4z"/>', 'Saved and unread', 'Keep a story for later, and see the ones you have not read yet.'],
  ['<circle cx="12" cy="12" r="8.5"/><path d="M3.5 12h17M12 3.5c5 5 5 12 0 17M12 3.5c-5 5-5 12 0 17"/>', 'Your language', 'Use the app in Telugu, English or Hindi, in a light or dark theme.'],
]

const nav = [['index', 'Home'], ['about', 'About us'], ['contact', 'Contact']]
const page = (id, title, desc, body) => `<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>${title}</title><meta name="description" content="${desc}">
<meta property="og:title" content="${title}"><meta property="og:description" content="${desc}">${d.domain ? `
<link rel="canonical" href="https://${d.domain}/${id === 'index' ? '' : id + '.html'}"><meta property="og:image" content="https://${d.domain}/img/logo.png">` : ''}
<meta name="theme-color" content="#1f6342"><link rel="icon" href="img/logo.png">
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Libre+Franklin:wght@400;500;600;700&family=Noto+Sans+Telugu:wght@400;600&display=swap">
<link rel="stylesheet" href="style.css?v=10"></head><body>
<a class="skip" href="#main">Skip to content</a>
<header><div class="wrap"><a class="brand" href="index.html"><img src="img/logo.png" width="52" height="37" alt="Minute 2 Minute"><span>Minute 2 Minute</span></a>
<nav aria-label="Main">${nav.map(([h, t]) => `<a href="${h}.html"${h === id ? ' aria-current="page"' : ''}>${t}</a>`).join('')}</nav></div></header>
<main id="main">${body}</main>
<footer><div class="wrap"><div><p><strong>Minute 2 Minute Short News (M2M)</strong></p><p>Published by ${d.company}<br>${d.address.join('<br>')}</p></div>
<div><a href="about.html">About us</a><a href="contact.html">Contact</a></div>
<div><a href="privacy.html">Privacy policy</a><a href="terms.html">Terms and community rules</a><a href="delete-account.html">Delete your account</a></div>
<p class="copy">© 2026 ${d.company}. All rights reserved.</p></div></footer>
<script>
// Tap a phone to bring it to the front; the pair turns slightly towards the pointer
const phones = document.querySelectorAll('.iphone')
phones.forEach((p) => p.addEventListener('click', () => phones.forEach((q) => q.classList.toggle('front', q === p))))
const stage = document.querySelector('.stage')
if (stage && matchMedia('(hover:hover) and (prefers-reduced-motion:no-preference)').matches) {
  const pair = stage.firstElementChild
  stage.addEventListener('pointermove', (e) => {
    const b = stage.getBoundingClientRect()
    pair.style.setProperty('--ry', ((e.clientX - b.left) / b.width - 0.5) * 14 + 'deg')
    pair.style.setProperty('--rx', (0.5 - (e.clientY - b.top) / b.height) * 8 + 'deg')
  })
  stage.addEventListener('pointerleave', () => { pair.style.removeProperty('--ry'); pair.style.removeProperty('--rx') })
}
</script></body></html>`
const top = (h, p) => `<div class="top"><div class="wrap"><h1>${h}</h1><p>${p}</p></div></div>`

const closing = `<section class="deep end"><div class="wrap"><img src="img/logo.png" width="104" height="74" alt=""><h2>${d.playStoreUrl ? 'Now on Google Play' : 'Coming soon on Google Play'}</h2><p class="te" lang="te">మీ జిల్లా వార్తలు.. నిమిషాల్లో</p><p>${d.playStoreUrl ? 'Free for Android phones.' : 'M2M is on its way to Android phones. Until then, contact us with news tips, adverts or questions.'}</p>${d.playStoreUrl ? play : '<a class="btn" href="contact.html">Contact us</a>'}</div></section>`

const pages = {
index: ['Minute 2 Minute (M2M) – Telugu short news app', 'Short local news from Telangana and Andhra Pradesh in Telugu. An app from Sreeja Sree Publication, Mahabubnagar.', `
<div class="hero"><div class="wrap"><div class="say"><p class="by"><img src="img/samayam.jpg" width="420" height="126" alt=""><span>From the publishers of Vekuva Samayam</span></p><h1>Your district’s news, in a minute</h1>
<p class="te" lang="te">మీ జిల్లా వార్తలు.. నిమిషాల్లో</p>
<p>Minute 2 Minute brings you short local stories in Telugu, from towns, mandals and villages across Telangana and Andhra Pradesh.</p><div class="btns">${play}<a class="btn ghost" href="#how">See how it works</a></div>
<ul class="nums"><li><strong>${telangana.length + andhra.length}</strong>districts in two states</li><li><strong>30 sec</strong>video reels</li><li><strong>3</strong>languages</li></ul></div>
<div class="stage"><div class="phones">${iphone('app-news.jpg', 498, 1049, 'A news story in the app: a photo, a Telugu headline and a short description', 'Show the news screen', 'front')}${iphone('app-menu.jpg', 427, 899, 'The app menu in Telugu', 'Show the menu screen', 'grey')}</div>
<div class="tags" aria-hidden="true"><p class="tag t1">${icon('<path d="M12 21s7-6.2 7-11.5A7 7 0 0 0 5 9.500C5 14.800 12 21 12 21z"/><circle cx="12" cy="9.500" r="2.500"/>')}<span>${te('మహబూబ్‌నగర్')}<small>Your district first</small></span></p>
<p class="tag t2">${icon('<rect x="3" y="5" width="18" height="14" rx="2"/><path d="M10 9l5 3-5 3z"/>')}<span>Video reels<small>Up to 30 seconds</small></span></p>
<p class="tag t3">${icon('<path d="M21 3L10 14M21 3l-7 18-4-7-7-4z"/>')}<span>WhatsApp share<small>One tap</small></span></p></div></div></div></div>
${strip('News categories in the app', categories.map(([t, e]) => `${te(t)} <small>${e}</small>`))}
<section><div class="wrap split about"><div><h2>A newspaper’s newsroom, in a short news app</h2>
<p class="lead">M2M stands for Minute 2 Minute. Each story gives you the photo, the headline and the main facts on one screen, in Telugu. You know what happened in your area without reading a full page.</p>
<div class="from"><img src="img/samayam.jpg" width="420" height="126" alt="Vekuva Samayam Telugu daily"><p>From ${d.company}, Mahabubnagar, publishers of the Telugu daily Vekuva Samayam.</p></div></div>
<dl class="facts"><div><dt>News from</dt><dd>Telangana and Andhra Pradesh</dd></div><div><dt>Languages</dt><dd>${te('తెలుగు')}, English, <span lang="hi">हिंदी</span></dd></div><div><dt>Story length</dt><dd>Up to 400 characters</dd></div><div><dt>Price</dt><dd>Free to read, no account needed</dd></div></dl></div></section>
<section class="tint" id="app"><div class="wrap"><h2>What is in the app</h2>
<ul class="feats">${features.map(([p, h, t]) => `<li>${icon(p)}<h3>${h}</h3><p>${t}</p></li>`).join('')}</ul></div></section>
<section id="how"><div class="wrap"><h2>Every story is read by an editor first</h2>
<ol class="path"><li><h3>A correspondent reports</h3><p>Registered reporters and correspondents send the photo and the facts from where it happened.</p></li>
<li><h3>An editor checks</h3><p>The newsroom reviews each report, corrects it, or sends it back.</p></li>
<li><h3>You read it</h3><p>The headline is up to 70 characters and the story up to 400, so it fits on one screen.</p></li></ol></div></section>
<section class="deep" id="districts"><div class="wrap"><h2>News from your own district</h2><p class="lead">Choose any district in Telangana or Andhra Pradesh, and the app brings you the news from there.</p></div>
<h3 class="wrap">Telangana ${te('తెలంగాణ')}</h3>${strip('Districts of Telangana', telangana.map(te), 'slow')}
<h3 class="wrap">Andhra Pradesh ${te('ఆంధ్రప్రదేశ్')}</h3>${strip('Districts of Andhra Pradesh', andhra.map(te), 'slow back')}</section>
<section class="tint" id="wishes"><div class="wrap split flip"><img class="poster" src="img/poster.jpg" width="658" height="846" loading="lazy" alt="A sample birthday wishes poster made in the app">
<div><h2>Wishes posters and magazines</h2><p class="lead">Celebrate someone in the app, or sit down with a longer read.</p>
<ul class="list"><li><h3>Birthday and anniversary wishes</h3><p>Add a photo, a name and your message. The app makes the poster, and it appears after an editor approves it.</p></li>
<li><h3>Magazines</h3><p>Open digital magazines inside the app, download them or share them.</p></li></ul></div></div></section>
<section id="reporters"><div class="wrap split"><div><h2>Report the news from your area</h2><p class="lead">Do you know what is happening in your town or village? Apply to be an M2M correspondent from inside the app.</p>
<ol class="steps"><li><h3>Apply in the app</h3><p>Open the menu, tap Correspondent Registration and fill in your details.</p></li><li><h3>Wait for approval</h3><p>Our team reviews your application.</p></li><li><h3>Send your news</h3><p>Sign in and send stories with photos or a short video. An editor checks each one before it is published.</p></li></ol></div>
<div class="peek"><img src="img/app-menu.jpg" width="427" height="899" loading="lazy" alt="The app menu, with Correspondent Registration in the list"></div></div></section>
<section class="tint" id="safety"><div class="wrap"><h2>Safe to read, easy to reach</h2>
<ul class="list two"><li><h3>Comments you can control</h3><p>Report a comment to our editors, or block a person so you no longer see their comments.</p></li>
<li><h3>Your data stays yours</h3><p>We do not sell your personal data. You can <a href="delete-account.html">delete your account</a> at any time. Read our <a href="privacy.html">privacy policy</a>.</p></li>
<li><h3>Clear rules</h3><p>The same <a href="terms.html#rules">community rules</a> apply to news, comments, wishes and adverts.</p></li>
<li><h3>Talk to us</h3><p>For a news tip, a correction, a complaint or an advert in the app, call ${d.phones.map((p) => `<a class="tel" href="tel:+91${p.replace(/\D/g, '')}">${p}</a>`).join(' or ')}, or see our <a href="contact.html">contact page</a>.</p></li></ul></div></section>
${closing}`],

about: ['About us – Minute 2 Minute (M2M)', 'Who publishes Minute 2 Minute Short News and how the newsroom works.', `
${top('Local news, kept short', 'Minute 2 Minute Short News (M2M) is a Telugu news app for Telangana and Andhra Pradesh, published from Mahabubnagar.')}
<section><div class="wrap split about"><div class="prose"><h2>Who we are</h2><p>M2M is published by ${d.company} (<span lang="te">${d.companyTelugu}</span>), which also publishes the Telugu daily Vekuva Samayam. We started the app for people who want to know what is happening in their own district without reading a full newspaper page.</p>
<img src="img/samayam.jpg" width="420" height="126" alt="Vekuva Samayam Telugu daily"></div>
<dl class="facts"><div><dt>Publisher</dt><dd>${d.company}</dd></div><div><dt>Newsroom</dt><dd>Mahabubnagar, Telangana</dd></div><div><dt>News from</dt><dd>Telangana and Andhra Pradesh</dd></div><div><dt>Languages</dt><dd>${te('తెలుగు')}, English, <span lang="hi">हिंदी</span></dd></div></dl></div></section>
<section class="tint covers"><div class="wrap"><h2>What we cover</h2><p class="lead">District, mandal and village news comes first. You will also find politics, business, sports, movies, weather, real estate, job openings and news from Telangana government departments.</p></div>
${strip('News categories in the app', categories.map(([t, e]) => `${te(t)} <small>${e}</small>`))}</section>
<section><div class="wrap"><h2>How a story is published</h2>
<ol class="path"><li><h3>Reported</h3><p>Reports come from our reporters and from registered correspondents.</p></li><li><h3>Reviewed</h3><p>An editor reviews each one before it appears in the app.</p></li><li><h3>Published with a name</h3><p>The writer’s name is shown with the story.</p></li></ol></div></section>
<section class="tint"><div class="wrap"><h2>Work with us</h2>
<ul class="list two"><li><h3>Become a correspondent</h3><p>Apply inside the app under Correspondent Registration. Our team reviews every application.</p></li>
<li><h3>Advertise</h3><p>Show your advert across a state or only in the districts you choose. <a href="contact.html">Contact us</a></p></li>
<li><h3>Corrections</h3><p>If we got something wrong, please tell us. Send the headline and the correct information through our <a href="contact.html">contact page</a>.</p></li>
<li><h3>Visit or call</h3><p>Our office is in Padmavathi Colony, Mahabubnagar. Phone numbers and visiting hours are on the <a href="contact.html">contact page</a>.</p></li></ul></div></section>
${closing}`],

contact: ['Contact us – Minute 2 Minute (M2M)', 'Phone, email and office address of Minute 2 Minute Short News, Mahabubnagar.', `
${top('Contact us', 'For news tips, corrections, adverts, or help with the app.')}
<section><div class="wrap cols"><div><h2>Phone</h2><p class="big">${phones}</p><p>Monday to Saturday, 9:30 AM to 6:30 PM</p></div>
<div><h2>Email</h2><p>${email}</p><p>Please include the story headline if you are writing about a story.</p></div>
<div><h2>Office</h2>${address}<p style="margin-top:12px">Visitors: Monday to Saturday, 10:00 AM to 6:00 PM. Closed on public holidays.</p></div>
<div id="complaints"><h2>Complaints</h2><p>For a complaint about a story, a comment or your personal data, write to our Grievance Officer:</p><p>${officer}</p><p>Include the headline or a screenshot, what is wrong, and how we can reach you. We acknowledge complaints within 24 hours and aim to resolve them within 15 days.</p></div></div></section>`],

privacy: ['Privacy policy – Minute 2 Minute (M2M)', 'What data the Minute 2 Minute app collects, why, who handles it and how to delete it.', `
${top('Privacy policy', `Last updated ${d.updated}. This policy covers the Minute 2 Minute (M2M) app and this website.`)}
<div class="doc"><div class="box"><p><strong>In short:</strong> you can read news without an account. We do not sell your personal data. You can delete your account at any time from the app or by writing to us.</p></div>
<h2>Who is responsible</h2><p>${d.company} publishes the app and decides how your data is used. Our address and phone numbers are on the <a href="contact.html">contact page</a>.</p>
<h2>What we collect and why</h2><div class="tbl"><table><thead><tr><th>Data</th><th>Why we use it</th></tr></thead><tbody>
<tr><td>Language, state and district</td><td>To show news in your language and from your area</td></tr>
<tr><td>Email address, name and password, if you create an account</td><td>To sign you in and show your name on your comments. If you have not given a name, the first part of your email address may be shown instead. Passwords are stored only in encrypted (hashed) form; we cannot read them.</td></tr>
<tr><td>Saved stories, likes and comments</td><td>To provide those features. Comments are public.</td></tr>
<tr><td>Name, mobile number, email, address and area, if you apply as a reporter or correspondent</td><td>To check your application and contact you</td></tr>
<tr><td>News reports, photos, videos, wishes and names you send in</td><td>To review them and, if approved, publish them in the app</td></tr>
<tr><td>Location, only if you allow it</td><td>To show your position on the map. We do not send your exact position to our servers or store it there.</td></tr>
<tr><td>Counts of stories opened, stories shared, and adverts seen or tapped</td><td>To know which stories and adverts are read. We count totals and do not link them to your name.</td></tr>
<tr><td>IP address and device type in server logs</td><td>To keep the service secure and fix faults</td></tr></tbody></table></div>
<p style="margin-top:22px">Some choices, such as your reading history and saved stories, are also kept on your phone.</p>
<h2>Permissions on your phone</h2><ul><li><strong>Location:</strong> optional, for the map only. The app works without it.</li><li><strong>Photos or camera:</strong> used only when you choose to add a picture to a report, wish or advert.</li></ul>
<h2>Who else handles data</h2><p>We do not sell personal data. These companies process it so the app can work:</p>
<ul><li><strong>Supabase:</strong> accounts, database and uploaded files</li><li><strong>Render:</strong> runs our app server</li><li><strong>Google Translate:</strong> receives the text of a story when it is translated</li><li><strong>OpenStreetMap:</strong> supplies map images, and so receives your IP address and the area of the map you view</li><li><strong>Google Fonts:</strong> supplies lettering for the app and this website, and so receives your IP address</li></ul>
<p>Some of these companies may keep data on servers outside India. We may also share data when the law requires it.</p>
<h2>How long we keep it</h2><p>We keep account data while your account is open. When you delete your account, your profile is anonymised and your saved stories and likes are removed. The <a href="delete-account.html">delete account page</a> explains exactly what is removed and what stays.</p>
<h2>Security</h2><p>Data travels between the app and our servers over encrypted connections, and only authorised staff can use the newsroom tools. No system is completely secure, so please use a strong password.</p>
<h2>Your rights</h2><p>You can ask to see, correct or delete your personal data, or withdraw a permission you gave. Write to ${email} or call us. If you are not satisfied, write to our <a href="contact.html#complaints">Grievance Officer</a>.</p>
<h2>Children</h2><p>The app is meant for a general audience and is not directed at children. Anyone under 18 should create an account or send photos only with a parent’s consent. If a child has given us data without it, contact us and we will remove it.</p>
<h2>Changes</h2><p>If we change this policy, we will publish the new version here with a new date.</p></div>`],

terms: ['Terms and community rules – Minute 2 Minute (M2M)', 'Rules for using the Minute 2 Minute app and for posting news, comments, wishes and adverts.', `
${top('Terms and community rules', `Last updated ${d.updated}. By using the Minute 2 Minute (M2M) app or this website, you agree to these terms.`)}
<div class="doc"><h2>Using the app</h2><p>The app is published by ${d.company}. You may read it for free without an account. If you create one, give correct details and keep your password private.</p>
<h2 id="rules">What you must not post</h2><p>These rules apply to news reports, photos, comments, wishes and adverts. Do not post:</p>
<ul><li>false news, or anything you know to be misleading</li><li>hate or abuse against a person, caste, religion, gender, region or community</li><li>threats, bullying, or calls for violence</li><li>nudity or sexual content, or anything that harms or exploits children</li><li>someone’s phone number, address or private photo without their permission</li><li>photos, videos or writing that belong to someone else</li><li>scams, spam, or adverts for illegal goods or services</li><li>anything else that breaks Indian law</li></ul>
<h2>Reporting a problem</h2><p>To report a comment, story, wish or advert, <a href="contact.html#complaints">contact us</a> with the headline or a screenshot. We may remove content or close accounts that break these rules.</p>
<h2>What you send us</h2><p>You remain the owner of what you send. By sending it, you allow us to edit, publish and share it in the app, in our newspaper and on our other channels. You confirm that it is yours to send, that the facts are correct, and that the people in photos have agreed where needed.</p><p>Our editors decide what is published. We may refuse, shorten or remove anything.</p>
<h2>Copyright</h2><p>Our stories, photos, logos and design are protected by copyright. You may share stories for personal use. Ask us in writing before copying or republishing them. If something in the app uses your work without permission, contact us with proof of ownership.</p>
<h2>Adverts</h2><p>Adverts are the responsibility of the advertiser. Please check an offer yourself before you pay or share your details.</p>
<h2>Limits</h2><p>We work to keep the news correct and the app running, but we cannot promise that it will always be free of errors or interruptions. Nothing in these terms limits rights you have under Indian law.</p>
<h2>Law and changes</h2><p>Indian law applies to these terms. We may update them and will publish the new version here with a new date.</p></div>`],

'delete-account': ['Delete your account – Minute 2 Minute (M2M)', 'How to delete your Minute 2 Minute (M2M) account and data, in the app or by request.', `
${top('Delete your account', `How to delete your Minute 2 Minute (M2M) account and the data that goes with it. The app is published by ${d.company}.`)}
<div class="doc"><h2>In the app</h2><ol><li>Open the app and sign in.</li><li>Open the <strong>Menu</strong> and tap <strong>Settings</strong> (<span lang="te">సెట్టింగ్‌లు</span>).</li><li>Tap <strong>Delete User Account &amp; Data</strong>.</li><li>Tap <strong>Permanently Delete</strong>.</li></ol><p>You are signed out and cannot use the account again. This cannot be undone.</p>
<h2>Without the app</h2><div class="box"><p>Email ${email} from the address you signed up with. Use the subject <strong>Delete my account</strong>.</p><p>You can also call ${d.phones.join(' or ')}. We will confirm that the account is yours, then delete it within 30 days.</p></div>
<h2>What happens to your data</h2><div class="tbl"><table><thead><tr><th>Data</th><th>When you delete your account</th></tr></thead><tbody>
<tr><td>Email, name and home district on your profile</td><td>Removed</td></tr><tr><td>Sign-in</td><td>Disabled permanently</td></tr><tr><td>Saved stories and likes</td><td>Deleted</td></tr>
<tr><td>Comments</td><td>Stay, shown as “Deleted user”. Ask us and we will remove them too.</td></tr>
<tr><td>Reporter or correspondent application (name, mobile, email, address)</td><td>Ask us by email or phone and we will delete it within 30 days</td></tr>
<tr><td>Wishes and photos you sent</td><td>Ask us by email or phone and we will delete them within 30 days</td></tr>
<tr><td>Published news reports, with the writer’s name</td><td>Kept as part of our news record</td></tr>
</tbody></table></div>
<h2>Delete some data, but keep the account</h2><p>You can remove saved stories and likes yourself in the app. To remove a comment, wish, photo or application, write to us with the details.</p></div>`],
}
rmSync(out, { recursive: true, force: true }); mkdirSync(out)
cpSync(new URL('src/img', here), new URL('img', out), { recursive: true }); cpSync(new URL('src/style.css', here), new URL('style.css', out))
for (const [id, p] of Object.entries(pages)) writeFileSync(new URL(`${id}.html`, out), page(id, ...p))
console.log(`Built ${Object.keys(pages).length} pages in public/`)
if (missing.length) console.log('Still blank in details.json:', missing.join(', '))
