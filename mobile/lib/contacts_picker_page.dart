import 'package:flutter/material.dart';
import 'package:flutter_contacts/flutter_contacts.dart';

import 'phone.dart';

/// A single selectable phone number from the device address book.
class ContactChoice {
  const ContactChoice({required this.name, required this.phone});

  final String name;

  /// Always a 10-digit Indian mobile number, ready for the member form.
  final String phone;
}

/// Khata-book style contact list: the landlord searches the device address
/// book and taps a number. Pops a [ContactChoice] back to the caller, or
/// `null` when cancelled / no contact was selected.
class ContactsPickerPage extends StatefulWidget {
  const ContactsPickerPage({super.key});

  @override
  State<ContactsPickerPage> createState() => _ContactsPickerPageState();
}

class _ContactsPickerPageState extends State<ContactsPickerPage> {
  final _search = TextEditingController();
  List<ContactChoice> _contacts = const [];
  bool _loading = true;
  bool _denied = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _denied = false;
      _error = null;
    });
    try {
      final status = await FlutterContacts.permissions.request(
        PermissionType.read,
      );
      if (status != PermissionStatus.granted) {
        if (!mounted) return;
        setState(() {
          _denied = true;
          _loading = false;
        });
        return;
      }
      final contacts = await FlutterContacts.getAll(
        properties: {ContactProperty.phone},
      );
      final choices = <ContactChoice>[];
      for (final contact in contacts) {
        final name = contact.displayName?.trim() ?? '';
        if (name.isEmpty) continue;
        // One row per valid number so a contact with several numbers lets the
        // landlord pick the exact one to store.
        for (final phone in contact.phones) {
          final number = normalizeIndianMobile(phone.number);
          if (number != null) {
            choices.add(ContactChoice(name: name, phone: number));
          }
        }
      }
      choices.sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
      if (!mounted) return;
      setState(() {
        _contacts = choices;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not read contacts from this device.';
        _loading = false;
      });
    }
  }

  Future<void> _openSettings() async {
    await FlutterContacts.permissions.openSettings();
    await _load();
  }

  List<ContactChoice> get _visible {
    final query = _search.text.trim().toLowerCase();
    if (query.isEmpty) return _contacts;
    return _contacts
        .where(
          (c) =>
              c.name.toLowerCase().contains(query) || c.phone.contains(query),
        )
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final showSearch = !_loading && !_denied && _error == null;
    return Scaffold(
      appBar: AppBar(title: const Text('Choose from contacts')),
      body: Column(
        children: [
          if (showSearch)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: TextField(
                controller: _search,
                decoration: const InputDecoration(
                  labelText: 'Search name or number',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_denied) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.contacts_outlined, size: 48),
              const SizedBox(height: 12),
              const Text(
                'Contacts access is off. Enable it in Settings to pick a tenant from your address book.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _openSettings,
                icon: const Icon(Icons.settings_outlined),
                label: const Text('Open settings'),
              ),
              TextButton(onPressed: _load, child: const Text('Try again')),
            ],
          ),
        ),
      );
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(onPressed: _load, child: const Text('Try again')),
            ],
          ),
        ),
      );
    }
    final visible = _visible;
    if (visible.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _contacts.isEmpty
                ? 'No contacts with a valid 10-digit mobile number were found.'
                : 'No contacts match your search.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 16),
      itemCount: visible.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final choice = visible[index];
        return ListTile(
          leading: CircleAvatar(
            child: Text(choice.name.substring(0, 1).toUpperCase()),
          ),
          title: Text(choice.name),
          subtitle: Text(choice.phone),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).pop(choice),
        );
      },
    );
  }
}
