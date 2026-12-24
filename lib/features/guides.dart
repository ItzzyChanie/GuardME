import 'package:url_launcher/url_launcher.dart';
import 'profile.dart';
import 'package:flutter/material.dart';
import '../ui.dart';

class Guides extends StatefulWidget {
  const Guides({super.key, required this.contacts});
  final VoidCallback contacts;
  @override
  State<Guides> createState() => _GuidesState();
}

class _GuidesState extends State<Guides> {
  String query = '';
  static const featured = [
    (
      'Emergency',
      'Typhoon Readiness',
      'Essential steps to take before, during, and after a storm in PH.',
      Icons.cyclone,
      blue,
    ),
    (
      'Safe Commute',
      'Jeepney & LRT/MRT Safety',
      'How to stay secure during your daily Metro Manila commute.',
      Icons.directions_bus,
      green,
    ),
  ];
  static const groups = {
    'Personal Safety': [
      (
        Icons.visibility,
        'Stay aware of surroundings',
        'Avoid using phones in crowded streets.',
      ),
      (
        Icons.location_on,
        'Share Live Location',
        'Keep trusted contacts updated on your trip.',
      ),
    ],
    'Digital Security': [
      (
        Icons.shield_outlined,
        'Avoid GCash Scams',
        'Never share your MPIN or OTP with anyone.',
      ),
      (
        Icons.password,
        'Secure Social Media',
        'Control who sees your photos and location.',
      ),
    ],
    'Travel Safety': [
      (
        Icons.travel_explore,
        'Solo Traveler Tips',
        'Navigating unfamiliar provinces safely.',
      ),
    ],
    'Emergency Response': [
      (
        Icons.vibration,
        "Earthquakes and aftershocks",
        "Protect your head and neck during shaking.",
      ),
      (
        Icons.tsunami,
        "Tsunami evacuation",
        "Know when to leave the beach without waiting for a warning.",
      ),
      (
        Icons.local_fire_department,
        "Home fire escape",
        "Plan two exits and a family meeting point.",
      ),
      (
        Icons.thunderstorm,
        "Lightning and thunderstorms",
        "Find safe shelter when you hear thunder.",
      ),
      (
        Icons.thermostat,
        "Heat exhaustion and heat stroke",
        "Recognize confusion or collapse as an emergency.",
      ),
      (
        Icons.pets,
        "Animal bites and rabies",
        "Act immediately after a bite or scratch.",
      ),
    ],
  };
  bool matches(String value) => value.toLowerCase().contains(query);
  @override
  Widget build(BuildContext context) => ListView(
    padding: gutter,
    children: [
      const Text('Safety Guides', style: heading),
      const SizedBox(height: 8),
      const Text('Available offline · Philippines', style: bodyStyle),
      const SizedBox(height: 24),
      searchBox(
        'Search safety tips…',
        (v) => setState(() => query = v.trim().toLowerCase()),
      ),
      for (final item in featured)
        if (matches('${item.$1} ${item.$2} ${item.$3}'))
          Padding(
            padding: const EdgeInsets.only(top: 20),
            child: panel([
              Align(
                alignment: Alignment.centerLeft,
                child: badge(item.$1, color: item.$5 == blue ? red : green),
              ),
              const SizedBox(height: 16),
              Text(item.$2, style: titleStyle),
              const SizedBox(height: 6),
              Text(item.$3, style: bodyStyle),
              const SizedBox(height: 14),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  Icon(item.$4, size: 46, color: item.$5.withValues(alpha: .2)),
                  FilledButton(
                    onPressed: () => openPage(context, GuidePage(item.$2)),
                    style: FilledButton.styleFrom(
                      foregroundColor: Colors.white,
                      backgroundColor: item.$5,
                    ),
                    child: const Text('Read Guide'),
                  ),
                ],
              ),
            ], padding: 22),
          ),
      for (final group in groups.entries)
        if (group.value.any(
          (item) => matches('${group.key} ${item.$2} ${item.$3}'),
        )) ...[
          const SizedBox(height: 28),
          Text(group.key, style: titleStyle),
          for (final item in group.value)
            if (matches('${group.key} ${item.$2} ${item.$3}'))
              ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  vertical: 10,
                  horizontal: 8,
                ),
                leading: tileIcon(
                  item.$1,
                  color: group.key == 'Travel Safety'
                      ? green
                      : group.key == 'Digital Security'
                      ? violet
                      : blue,
                ),
                title: Text(item.$2, style: labelStyle),
                subtitle: Text(item.$3, style: bodyStyle),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => openPage(context, GuidePage(item.$2)),
              ),
        ],
      const SizedBox(height: 24),
      if (!featured.any((i) => matches('${i.$1} ${i.$2} ${i.$3}')) &&
          !groups.entries.any(
            (g) => g.value.any((i) => matches('${g.key} ${i.$2} ${i.$3}')),
          ))
        const Text('No guides found. Try another keyword.'),
      OutlinedButton.icon(
        onPressed: widget.contacts,
        icon: const Icon(Icons.contact_phone_outlined),
        label: const Text('Contacts and hotlines'),
      ),
    ],
  );
}

class GuidePage extends StatelessWidget {
  const GuidePage(this.title, {super.key});
  final String title;
  static const articles = {
    'Typhoon Readiness': (
      'DOST-PAGASA · Floods',
      [
        'Check PAGASA warnings and your barangay evacuation plan. Pack water, medicines, a flashlight and a radio.',
        'Follow evacuation orders early. Move to higher ground before routes flood.',
        'Avoid floodwater and fallen wires. Return only when local authorities advise it is safe.',
      ],
      [
        'Subaybayan ang babala ng PAGASA at alamin ang likasan ng barangay. Maghanda ng tubig, gamot, flashlight at radyo.',
        'Lumikas agad kapag inutusan. Pumunta sa mataas na lugar bago bumaha.',
        'Iwasan ang baha at bumagsak na kawad. Bumalik lamang kapag pinayagan ng mga awtoridad.',
      ],
    ),
    'Jeepney & LRT/MRT Safety': (
      'PNP and LRTA · Commuter safety',
      [
        'Check the jeepney route or train direction before boarding. Keep your fare ready and your wallet out of sight.',
        'Hold your closed bag in front when boarding or leaving. Hold a handrail when standing and keep aisles clear.',
        'If someone threatens you, move toward other passengers. Tell the driver or station guard when safe.',
      ],
      [
        'Tingnan ang ruta ng jeep o tren bago sumakay. Ihanda ang pamasahe at itago ang pitaka.',
        'Isara at hawakan sa harap ang bag. Kumapit sa hawakan at huwag harangan ang daanan.',
        'Kung may nagbabanta, lumapit sa ibang pasahero. Magsabi sa drayber o guwardiya kapag ligtas na.',
      ],
    ),
    'Stay aware of surroundings': (
      'PNP · Public safety',
      [
        'Put your phone away before crossing streets or entering crowds.',
        'Notice exits and staffed places along your route.',
        'If followed, enter a busy staffed shop and ask for assistance. Call 911 if in danger.',
      ],
      [
        'Itabi ang telepono bago tumawid o pumasok sa mataong lugar.',
        'Hanapin ang mga labasan at lugar na may guwardiya.',
        'Kung sinusundan, pumasok sa mataong tindahan at humingi ng tulong. Tumawag sa 911 kung nanganganib.',
      ],
    ),
    'Share Live Location': (
      'National Privacy Commission · Personal data',
      [
        'Agree on a check-in time with someone you trust.',
        'Use a private conversation in a messaging app with timed location sharing. Verify the recipient first.',
        'End sharing after arrival. GuardME SOS can include coordinates but does not share a live tracking link.',
      ],
      [
        'Magtakda ng oras ng pagbalita sa pinagkakatiwalaan mo.',
        'Sa pribadong chat, tiyakin ang tatanggap at limitahan ang oras ng pagbabahagi ng lokasyon.',
        'Itigil ito pagdating. Maaaring kasama sa GuardME SOS ang lokasyon ngunit walang live tracking link.',
      ],
    ),
    'Avoid GCash Scams': (
      'GCash Help Center · Account protection',
      [
        'Keep your MPIN and OTP private, even if a caller claims to be support.',
        'Ignore links in unexpected messages. Open GCash yourself to check activity.',
        'Report suspicious transactions through the official Help Center.',
      ],
      [
        'Ilihim ang MPIN at OTP kahit magpakilalang taga-GCash ang tumatawag.',
        'Huwag buksan ang link sa di-inaasahang mensahe. Suriin ang transaksiyon sa GCash app.',
        'Iulat sa opisyal na Help Center ang kahina-hinalang transaksiyon.',
      ],
    ),
    'Secure Social Media': (
      'National Privacy Commission · Sharing photos and videos',
      [
        'Check who can see your posts and restrict the audience.',
        'Remove addresses, tickets and ID details from photos before posting.',
        'Ask permission before posting someone else’s photo. Avoid public location tags.',
      ],
      [
        'Suriin at limitahan kung sino ang makakakita ng mga post mo.',
        'Itago ang tirahan, tiket at detalye ng ID sa larawan bago mag-post.',
        'Magpaalam bago mag-post ng litrato ng iba. Huwag isapubliko ang lokasyon.',
      ],
    ),
    'Solo Traveler Tips': (
      'Department of Tourism · Travel advisories',
      [
        'Plan transport and accommodation ahead. Check DOT accreditation when booking.',
        'Give a trusted person your route and expected arrival time privately.',
        'Keep an offline copy of your address and return route in case you lose signal.',
      ],
      [
        'Planuhin ang biyahe at tutuluyan. Suriin ang akreditasyon ng DOT bago mag-book.',
        'Ipaalam nang pribado sa pinagkakatiwalaan ang ruta at oras ng pagdating.',
        'Magtabi ng offline na kopya ng address at ruta pauwi kung mawalan ng signal.',
      ],
    ),
    "Earthquakes and aftershocks": (
      "CDC · Staying safe during an earthquake",
      [
        "If you are indoors, stay inside during the shaking. Get down on your hands and knees so a jolt cannot knock you over. Move away from glass if you can do so safely.",
        "Take cover under a sturdy desk. Hold a leg of the desk so you can move with it. Without cover, crouch by an interior wall and protect your head and neck with your arms.",
        "If you are outside, stay clear of buildings, power lines and trees. In a wheelchair, lock the wheels and cover your head and neck.",
        "Expect aftershocks and repeat these steps if shaking starts again. On the coast, head for higher ground as soon as you can move safely.",
      ],
      [
        "Kung nasa loob, manatili roon habang lumilindol. Lumuhod at itukod ang mga kamay. Lumayo sa salamin kung ligtas.",
        "Sumilong sa ilalim ng matibay na mesa at kumapit sa paa nito. Kung walang masisilungan, yumuko sa tabi ng panloob na dingding at takpan ang ulo at batok.",
        "Sa labas, lumayo sa gusali, kable at puno. Kung gumagamit ng wheelchair, ikandado ang mga gulong at takpan ang ulo at batok.",
        "Maaaring may kasunod na pagyanig. Ulitin ang mga hakbang. Sa baybayin, pumunta sa mataas na lugar kapag ligtas nang kumilos.",
      ],
    ),
    "Tsunami evacuation": (
      "National Weather Service · During a tsunami",
      [
        "Near the coast, shaking, a sudden rise or retreat of the sea, or a loud roar can be a natural warning. Protect yourself during shaking first.",
        "As soon as you can move safely, leave the shore. Follow evacuation signs toward high ground or farther inland. Do not wait for a phone alert or stop to film.",
        "Stay away from rivers and waterways connected to the sea. Several waves may arrive. Return only after authorities give the all-clear.",
      ],
      [
        "Sa baybayin, babala ang lindol, biglang pagtaas o pag-urong ng dagat, o malakas na ugong. Protektahan muna ang sarili habang lumilindol.",
        "Kapag ligtas nang kumilos, lumikas agad sa mataas na lugar o palayo sa dagat. Sundin ang mga karatula. Huwag nang maghintay ng alerto o kumuha ng video.",
        "Lumayo sa ilog at daluyang konektado sa dagat. Maaaring sumunod ang iba pang alon. Bumalik lamang kapag pinayagan ng mga awtoridad.",
      ],
    ),
    "Home fire escape": (
      "Bureau of Fire Protection · Fire safety for young adults (PDF)",
      [
        "Walk through your home together. Find two ways out of each room where possible. Clear blocked exits and decide who will help anyone who needs assistance.",
        "When the alarm sounds, leave immediately. Use the stairs in a high-rise. If your clothes catch fire, stop, drop to the ground, cover your face and roll.",
        "Meet at a fixed point outside, such as a gate across the road. Call 911 from safety. Tell firefighters if anyone is missing and where they were last seen. Stay outside.",
      ],
      [
        "Libutin ang bahay kasama ang pamilya. Maghanap ng dalawang labasan sa bawat silid kung maaari. Alisin ang mga harang at magtalaga ng tutulong sa nangangailangan.",
        "Kapag tumunog ang alarma, lumabas agad. Gamitin ang hagdan. Kung nagliyab ang damit, huminto, dumapa, takpan ang mukha at gumulong.",
        "Magkita sa napiling ligtas na lugar sa labas. Tumawag sa 911. Sabihin sa mga bumbero kung sino ang nawawala at saan huling nakita. Huwag bumalik sa loob.",
      ],
    ),
    "Lightning and thunderstorms": (
      "National Weather Service · Lightning safety",
      [
        "At the first sound of thunder, leave open areas and water. Get inside a substantial building or an enclosed metal-roofed vehicle with all windows closed.",
        "A lone tree, a covered court with open sides and a beach umbrella cannot protect you. Indoors, stay away from windows, plumbing and equipment plugged into outlets.",
        "Wait at least 30 minutes after the last thunder before going out. Restart the timer if you hear thunder again, even if the rain has stopped.",
      ],
      [
        "Sa unang kulog, umahon sa tubig at umalis sa bukas na lugar. Pumasok sa matibay na gusali o kotseng metal ang bubong at sarado ang mga bintana.",
        "Hindi ligtas sa ilalim ng nag-iisang puno, bukas na covered court o payong. Sa loob, lumayo sa bintana, gripo at kagamitang nakasaksak.",
        "Maghintay nang hindi bababa sa 30 minuto mula sa huling kulog. Simulan muli ang bilang kapag kumulog kahit tumila na ang ulan.",
      ],
    ),
    "Heat exhaustion and heat stroke": (
      "CDC / NIOSH · Heat-related illnesses and first aid",
      [
        "Heavy sweating, headache, weakness, nausea or dizziness in the heat can signal heat exhaustion. Stop activity, move to a cool place and seek medical evaluation.",
        "If the person is fully alert and can swallow, offer frequent small sips of cool water. Apply cool wet cloths to the face and neck. Stay with them.",
        "Confusion, slurred speech, seizures or loss of consciousness can mean heat stroke, even if the person is sweating. Call 911 immediately.",
        "Start cooling while help is coming. Move them into shade, remove excess outer layers, wet the skin and fan them. Never give a drink to someone who cannot swallow safely.",
      ],
      [
        "Maaaring senyales ng heat exhaustion ang matinding pawis, sakit ng ulo, panghihina, pagduduwal o pagkahilo. Itigil ang gawain, magpalamig at magpatingin.",
        "Kung alerto at kayang lumunok, painumin ng malamig na tubig nang paunti-unti. Lagyan ng malamig na basang tela ang mukha at batok. Samahan siya.",
        "Ang pagkalito, bulol na pananalita, kombulsyon o pagkawala ng malay ay maaaring heat stroke kahit pinagpapawisan. Tumawag agad sa 911.",
        "Habang hinihintay ang tulong, dalhin sa lilim, alisin ang sobrang damit, basain ang balat at paypayan. Huwag painumin kung hindi ligtas lumunok.",
      ],
    ),
    "Animal bites and rabies": (
      "World Health Organization · Rabies and post-exposure care",
      [
        "After a bite or scratch from a potentially infected animal, wash the wound immediately with soap and plenty of running water for at least 15 minutes.",
        "Seek urgent medical care at an animal bite treatment center or hospital. A small scratch without bleeding can still need treatment. Mention any saliva that reached broken skin, eyes or mouth.",
        "Tell the clinician when it happened and whether you have had rabies vaccines. Ask about preventive vaccination and immunoglobulin. Follow the prescribed schedule without waiting for symptoms.",
      ],
      [
        "Kung nakagat o nakalmot ng hayop na posibleng may rabies, hugasan agad ang sugat gamit ang sabon at dumadaloy na tubig nang hindi bababa sa 15 minuto.",
        "Magpunta agad sa animal bite treatment center o ospital. Kahit gasgas na hindi dumugo ay maaaring mangailangan ng lunas. Sabihin kung may laway na napunta sa sugat, mata o bibig.",
        "Sabihin kung kailan nangyari at kung nabakunahan na laban sa rabies. Itanong ang bakuna at immunoglobulin. Sundin ang iskedyul ng gamutan. Huwag hintayin ang sintomas.",
      ],
    ),
  };
  static const sources = {
    "Typhoon Readiness": [
      (
        "PAGASA flood preparedness",
        "https://pagasa.dost.gov.ph/learning-tools/floods",
      ),
    ],
    "Jeepney & LRT/MRT Safety": [
      (
        "PNP guidance published by PIA",
        "https://pia.gov.ph/news/pnp-warns-public-vs-theft-fire-hazards-this-holiday-season/",
      ),
      (
        "LRTA passenger safety reminders",
        "https://www.lrta.gov.ph/lrta-urges-lrt-2-passengers-to-prioritize-safety-over-social-media-trends/",
      ),
    ],
    "Stay aware of surroundings": [
      (
        "PNP guidance published by PIA",
        "https://pia.gov.ph/news/pnp-warns-public-vs-theft-fire-hazards-this-holiday-season/",
      ),
    ],
    "Share Live Location": [
      (
        "National Privacy Commission guidance",
        "https://privacy.gov.ph/reminder-on-sharing-photos-and-videos-containing-personal-data/",
      ),
      (
        "PNP guidance published by PIA",
        "https://pia.gov.ph/news/pnp-warns-public-vs-theft-fire-hazards-this-holiday-season/",
      ),
    ],
    "Avoid GCash Scams": [
      (
        "GCash account protection advice",
        "https://help.gcash.com/hc/en-us/articles/19578518834457-How-can-I-protect-my-GCash-account",
      ),
    ],
    "Secure Social Media": [
      (
        "National Privacy Commission guidance",
        "https://privacy.gov.ph/reminder-on-sharing-photos-and-videos-containing-personal-data/",
      ),
    ],
    "Solo Traveler Tips": [
      (
        "Department of Tourism booking advice",
        "https://www.tourism.gov.ph/dot/news/the-philippines-remains-open-for-business-and-tourism/",
      ),
      (
        "PNP guidance published by PIA",
        "https://pia.gov.ph/news/pnp-warns-public-vs-theft-fire-hazards-this-holiday-season/",
      ),
    ],
    "Earthquakes and aftershocks": [
      (
        "CDC · Staying safe during an earthquake",
        "https://www.cdc.gov/earthquakes/safety/stay-safe-during-an-earthquake.html",
      ),
      (
        "PHIVOLCS · Agusan del Sur earthquake briefer",
        "https://www.phivolcs.dost.gov.ph/briefer-on-the-recent-earthquakes-in-talacogon-agusan-del-sur-as-of-27-december-2024/",
      ),
    ],
    "Tsunami evacuation": [
      (
        "National Weather Service · During a tsunami",
        "https://www.weather.gov/safety/tsunami-during",
      ),
      (
        "PHIVOLCS · Offshore Sarangani earthquake and tsunami",
        "https://www.phivolcs.dost.gov.ph/primer-on-the-08-june-2026-magnitude-mw-7-8-offshore-sarangani-earthquake/",
      ),
    ],
    "Home fire escape": [
      (
        "Bureau of Fire Protection · Fire safety for young adults (PDF)",
        "https://bfp.gov.ph/wp-content/uploads/2024/08/Volume-3-Fire-Safety-for-Young-Adults.pdf#page=128",
      ),
      (
        "US Fire Administration · Home escape plans",
        "https://www.usfa.fema.gov/prevention/home-fires/prepare-for-fire/home-fire-escape-plans/",
      ),
    ],
    "Lightning and thunderstorms": [
      (
        "National Weather Service · Lightning safety",
        "https://www.weather.gov/safety/lightning-tips",
      ),
    ],
    "Heat exhaustion and heat stroke": [
      (
        "CDC / NIOSH · Heat-related illnesses and first aid",
        "https://www.cdc.gov/niosh/heat-stress/about/illnesses.html",
      ),
    ],
    "Animal bites and rabies": [
      (
        "World Health Organization · Rabies and post-exposure care",
        "https://www.who.int/news-room/fact-sheets/detail/rabies",
      ),
    ],
  };
  @override
  Widget build(BuildContext context) {
    final article = articles[title]!;
    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(),
        title: const Text('Safety guide'),
      ),
      body: SafeArea(
        child: ListView(
          padding: gutter,
          children: [
            Text(title, style: heading),
            const SizedBox(height: 20),
            for (final (index, step)
                in (filipino.value ? article.$3 : article.$2).indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: panel([
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CircleAvatar(
                        radius: 16,
                        backgroundColor: blue,
                        foregroundColor: Colors.white,
                        child: FittedBox(child: Text('${index + 1}')),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          step,
                          style: const TextStyle(fontSize: 17, height: 1.55),
                        ),
                      ),
                    ],
                  ),
                ]),
              ),
            const Divider(),
            Text(
              filipino.value ? 'Mga sanggunian' : 'Sources and resources',
              style: titleStyle,
            ),
            Text(
              filipino.value
                  ? 'Kailangan ng internet para sa mga link.'
                  : 'Links open online. The steps above work offline.',
              style: bodyStyle,
            ),
            for (final source in sources[title]!)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(source.$1),
                trailing: const Icon(Icons.open_in_new),
                onTap: () async {
                  try {
                    if (await launchUrl(
                      Uri.parse(source.$2),
                      mode: LaunchMode.externalApplication,
                    )) {
                      return;
                    }
                  } catch (_) {}
                  if (context.mounted) {
                    await showDialog<void>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        scrollable: true,
                        title: const Text('Could not open source'),
                        content: SelectableText(source.$2),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('Close'),
                          ),
                        ],
                      ),
                    );
                  }
                },
              ),
          ],
        ),
      ),
    );
  }
}
