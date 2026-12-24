import 'package:flutter/services.dart';
import 'package:flutter/material.dart';

import '../../services/safety_services.dart';
import '../../ui.dart';

class ContactsPage extends StatefulWidget {
  const ContactsPage({super.key, required this.settings, required this.save});
  final SafetySettings settings;
  final Future<void> Function(SafetySettings) save;

  @override
  State<ContactsPage> createState() => _ContactsPageState();
}

class _ContactsPageState extends State<ContactsPage> {
  String query = '';
  static const hotlines = [
    (
      Icons.emergency_outlined,
      'Emergency dispatch',
      'National emergency hotline',
      '911',
    ),
    (
      Icons.local_police_outlined,
      'Police · PNP',
      'Ask the dispatcher for police assistance.',
      '911',
    ),
    (
      Icons.local_fire_department_outlined,
      'Fire · BFP',
      'Report a fire or request rescue.',
      '911',
    ),
    (
      Icons.local_hospital_outlined,
      'Medical emergency',
      'Request emergency medical assistance.',
      '911',
    ),
    (
      Icons.bloodtype_outlined,
      'Philippine Red Cross',
      'Emergency hotline',
      '143',
    ),
  ];
  bool matches(TrustedContact contact) {
    final digits = query.replaceAll(RegExp(r'[ ()+.-]'), '');
    return contact.name.toLowerCase().contains(query) ||
        contact.phone.contains(query) ||
        (digits.isNotEmpty &&
            contact.phone.replaceFirst('+63', '0').contains(digits)) ||
        contact.phone == TrustedContact.normalizePhone(query);
  }

  List<TrustedContact> get contacts => widget.settings.contacts;
  Future<void> _call(String phone) async {
    final result = await SafetyCommunication(
      testMode: widget.settings.testMode,
    ).dial(phone);
    if (!mounted || result == Handoff.opened) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result == Handoff.simulated
              ? 'Test mode · Dialer simulated.'
              : 'Could not open the dialer.',
        ),
      ),
    );
  }

  Future<void> _edit(BuildContext context, [TrustedContact? original]) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _ContactEditor(
        original: original,
        save: (contact) => widget.save(widget.settings.upsert(contact)),
      ),
    );
  }

  Future<void> _delete(BuildContext context, TrustedContact contact) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text('Remove ${contact.name}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await widget.save(widget.settings.remove(contact.id));
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not remove the contact. Try again.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: gutter,
      children: [
        const Text('Emergency Contacts', style: heading),
        const SizedBox(height: 8),
        const Text(
          'Manage your trusted responders and quick access hotlines.',
          style: bodyStyle,
        ),
        const SizedBox(height: 24),
        searchBox(
          'Search contacts or services…',
          (v) => setState(() => query = v.trim().toLowerCase()),
        ),
        const SizedBox(height: 18),
        section(
          'Trusted Contacts',
          action: TextButton.icon(
            onPressed: () => _edit(context),
            icon: const Icon(Icons.add),
            label: const Text('Add New'),
          ),
        ),
        const SizedBox(height: 10),
        if (contacts.isEmpty)
          const Text(
            'No trusted contacts yet. Add one for SOS.',
            style: bodyStyle,
          ),
        if (contacts.isNotEmpty && !contacts.any(matches))
          const Text('No matching contacts.'),
        for (final contact in contacts)
          if (matches(contact))
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: panel([
                Row(
                  children: [
                    tileIcon(Icons.person_outline),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        spacing: 4,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(contact.name, style: titleStyle),
                          Text(
                            !contact.valid
                                ? 'Edit invalid contact'
                                : widget.settings.duplicate(contact)
                                ? 'Duplicate number. Edit or remove.'
                                : contact.selected
                                ? 'Selected for SOS'
                                : 'Excluded from SOS',
                            style: labelStyle.copyWith(
                              color: accent(context, blue),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (contact.selected &&
                        contact.valid &&
                        !widget.settings.duplicate(contact))
                      const Icon(Icons.check_circle, color: violet),
                  ],
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    const Icon(Icons.call_outlined, size: 18),
                    const SizedBox(width: 12),
                    Expanded(child: Text(contact.phone, style: bodyStyle)),
                  ],
                ),
                const SizedBox(height: 22),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: contact.valid
                            ? () => _call(contact.phone)
                            : null,
                        icon: const Icon(Icons.call, size: 18),
                        label: Text(
                          widget.settings.testMode ? 'Test call' : 'Call',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filledTonal(
                      tooltip: 'Edit ${contact.name}',
                      onPressed: () => _edit(context, contact),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                    IconButton(
                      tooltip: 'Remove ${contact.name}',
                      onPressed: () => _delete(context, contact),
                      icon: const Icon(Icons.delete_outline, color: red),
                    ),
                  ],
                ),
              ], padding: 20),
            ),
        if (contacts.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 88),
              child: OutlinedButton(
                onPressed: () => _edit(context),
                style: OutlinedButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                  side: const BorderSide(color: Color(0xffc3c6d7)),
                ),
                child: const Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CircleAvatar(
                      backgroundColor: soft,
                      child: Icon(Icons.person_add_alt),
                    ),
                    SizedBox(height: 10),
                    Text('Add trusted contact'),
                  ],
                ),
              ),
            ),
          ),
        const SizedBox(height: 32),
        const Text('Government Emergency Hotlines', style: titleStyle),
        const SizedBox(height: 6),
        Text(
          widget.settings.testMode
              ? 'Test mode simulates calls. For a real emergency, dial 911 directly.'
              : 'Calls open your phone dialer. Give your location first.',
          style: bodyStyle,
        ),
        if (!hotlines.any(
          (h) => '${h.$2} ${h.$3} ${h.$4}'.toLowerCase().contains(query),
        ))
          const Text('No matching hotlines.'),
        for (final h in hotlines)
          if ('${h.$2} ${h.$3} ${h.$4}'.toLowerCase().contains(query))
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: panel([
                Row(
                  children: [
                    tileIcon(h.$1),
                    const SizedBox(width: 12),
                    Expanded(child: Text(h.$2, style: labelStyle)),
                    IconButton(
                      tooltip: 'Copy ${h.$4}',
                      onPressed: () async {
                        try {
                          await Clipboard.setData(ClipboardData(text: h.$4));
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Copied ${h.$4}')),
                            );
                          }
                        } catch (_) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Could not copy number.'),
                              ),
                            );
                          }
                        }
                      },
                      icon: const Icon(Icons.copy_outlined),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(h.$3, style: bodyStyle),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () => _call(h.$4),
                  icon: const Icon(Icons.call),
                  label: Text(
                    '${widget.settings.testMode ? "Test call" : "Call"} ${h.$4}',
                  ),
                ),
              ]),
            ),
      ],
    );
  }
}

class _ContactEditor extends StatefulWidget {
  const _ContactEditor({required this.original, required this.save});

  final TrustedContact? original;
  final Future<void> Function(TrustedContact) save;

  @override
  State<_ContactEditor> createState() => _ContactEditorState();
}

class _ContactEditorState extends State<_ContactEditor> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.original?.name);
  late final _phone = TextEditingController(text: widget.original?.phone);
  late bool _selected = widget.original?.selected ?? true;
  bool _saving = false;
  String? _error;

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.save(
        TrustedContact(
          id: widget.original?.id,
          name: _name.text.trim(),
          phone: TrustedContact.normalizePhone(_phone.text)!,
          selected: _selected,
        ),
      );
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error is DuplicatePhone
            ? 'This number is already saved.'
            : 'Could not save the contact. Try again.';
      });
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      title: Text(widget.original == null ? 'Add contact' : 'Edit contact'),
      scrollable: true,
      content: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 10,
          children: [
            TextFormField(
              controller: _name,
              enabled: !_saving,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              maxLength: 70,
              decoration: const InputDecoration(labelText: 'Name'),
              validator: (value) =>
                  value == null || value.trim().isEmpty ? 'Enter a name' : null,
            ),
            TextFormField(
              controller: _phone,
              enabled: !_saving,
              keyboardType: TextInputType.phone,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              onChanged: (_) => setState(() => _error = null),
              decoration: const InputDecoration(
                labelText: 'Phone number',
                hintText: '09XXXXXXXXX',
                errorMaxLines: 3,
              ),
              validator: (value) =>
                  TrustedContact.normalizePhone(value ?? '') == null
                  ? 'Use 11 digits starting with 09 or a valid number with a country code.'
                  : null,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Include in SOS'),
              value: _selected,
              onChanged: _saving
                  ? null
                  : (value) => setState(() => _selected = value),
            ),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed:
              _saving || TrustedContact.normalizePhone(_phone.text) == null
              ? null
              : _save,
          child: const Text('Save'),
        ),
      ],
    ),
  );
}
