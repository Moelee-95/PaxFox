import 'package:flutter/material.dart';

import 'currency_exchange_screen.dart';

import 'package:url_launcher/url_launcher.dart';

import '../core/presentation/undo_button.dart';
import '../core/presentation/busy_label.dart';

import '../core/data/ledger_store.dart';
import '../core/data/recurring_notifications.dart';
import '../core/presentation/async_action.dart';
import '../core/presentation/info_button.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.store});
  final LedgerStore store;
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final form = GlobalKey<FormState>();
  late final TextEditingController timeout = TextEditingController(
    text: '${widget.store.invoiceTimeoutSeconds}',
  );
  late final sourceUrl = TextEditingController(
    text: widget.store.geminiConfigUrl,
  );
  late final manualKey = TextEditingController(
    text: widget.store.geminiManualKey,
  );
  late bool useManualKey = widget.store.geminiUseManualKey;
  bool showKey = false;
  late final action = AsyncAction()..addListener(() => setState(() {}));
  late final notificationAction = AsyncAction()
    ..addListener(() => setState(() {}));

  Future<void> setNotifications(bool enabled) async {
    await notificationAction.run(() async {
      final reminders = RecurringNotifications.instance;
      if (enabled &&
          reminders != null &&
          !await reminders.requestPermissions()) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Notification permission is disabled. Enable notifications for PaxFox in your phone settings, then try again.',
              ),
            ),
          );
        }
        return;
      }
      await widget.store.saveNotificationsEnabled(enabled);
      if (reminders != null) {
        reminders.sync();
        await reminders.settled;
      }
    }, failureMessage: 'Could not update notifications. Please retry.');
  }

  bool get saving => action.busy;
  String? get error => action.error;
  @override
  void dispose() {
    timeout.dispose();
    sourceUrl.dispose();
    manualKey.dispose();
    action.dispose();
    notificationAction.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      actions: [UndoButton(store: widget.store)],
      title: const Text('Settings'),
    ),
    body: Form(
      key: form,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          24 + MediaQuery.paddingOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SettingsSection(
              title: 'Notifications',
              icon: Icons.notifications_outlined,
              info: const InfoButton(
                title: 'Payment reminders',
                message: 'Phone reminders cover manual recurring payments and debt deadlines. Changes apply immediately. Turning this off removes phone reminders; pending payments and the notification bell inside PaxFox remain available. Your phone must also allow notifications for PaxFox.',
              ),
              children: [
                ListenableBuilder(
                  listenable: widget.store,
                  builder: (context, _) => SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Payment reminder notifications'),
                    subtitle: const Text(
                      'Recurring payments and debt deadlines',
                    ),
                    value: widget.store.notificationsEnabled,
                    onChanged: notificationAction.busy
                        ? null
                        : setNotifications,
                  ),
                ),
                if (notificationAction.error != null)
                  Text(
                    notificationAction.error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            _SettingsSection(
              title: 'Currency',
              icon: Icons.currency_exchange,
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Currency exchange defaults'),
                  subtitle: const Text(
                    'Rates for debts, receivables and settlements',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          CurrencyExchangeScreen(store: widget.store),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _SettingsSection(
              title: 'Invoice scanning',
              icon: Icons.document_scanner_outlined,
              info: const InfoButton(
                title: 'Invoice scanning settings',
                message: 'Selected documents are sent to Gemini for extraction. Settings below apply to the next scan. The timeout covers image preparation, connection and extraction (30 to 900 seconds; default 180). Longer invoices may need more time. Cancel and Back remain available. Progress shows the current stage and elapsed time rather than a completion percentage. Scanner credentials are saved locally on this device.',
              ),
              children: [
                TextFormField(
                  controller: timeout,
                  enabled: !saving,
                  decoration: const InputDecoration(
                    labelText: 'Extraction timeout (seconds)',
                  ),
                  keyboardType: TextInputType.number,
                  validator: (s) {
                    final value = int.tryParse(s?.trim() ?? '');
                    return value == null || value < 30 || value > 900
                        ? 'Enter a whole number from 30 to 900.'
                        : null;
                  },
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Scanner connection',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    const InfoButton(
                      title: 'Get a Gemini API key',
                      message: 'Use the encrypted configuration source or select Manual API key to use your own key. To create a key, sign in to Google AI Studio. Copy it, select Manual API key, paste it below, then save settings.',
                      details: _GeminiKeyHelpLinks(),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<bool>(
                  isExpanded: true,
                  initialValue: useManualKey,
                  decoration: const InputDecoration(
                    labelText: 'Gemini key source',
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: false,
                      child: Text(
                        'Online encrypted JSON',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    DropdownMenuItem(
                      value: true,
                      child: Text(
                        'Manual API key',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                  onChanged: saving
                      ? null
                      : (value) => setState(() => useManualKey = value!),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: sourceUrl,
                  enabled: !saving && !useManualKey,
                  decoration: const InputDecoration(
                    labelText: 'Encrypted JSON source URL',
                  ),
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  validator: (value) =>
                      LedgerStore.validGeminiConfigUrl(value ?? '')
                      ? null
                      : 'Enter a valid HTTPS URL.',
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: manualKey,
                  enabled: !saving && useManualKey,
                  obscureText: !showKey,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: 'Manual Gemini API key',
                    suffixIcon: IconButton(
                      tooltip: showKey ? 'Hide API key' : 'Show API key',
                      onPressed: saving
                          ? null
                          : () => setState(() => showKey = !showKey),
                      icon: Icon(
                        showKey ? Icons.visibility_off : Icons.visibility,
                      ),
                    ),
                  ),
                  validator: (value) =>
                      !useManualKey || LedgerStore.validGeminiKey(value ?? '')
                      ? null
                      : 'Enter a valid Gemini API key.',
                ),
                const SizedBox(height: 16),
                if (error != null)
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: saving
                      ? null
                      : () async {
                          if (!form.currentState!.validate()) {
                            return;
                          }
                          final saved = await action.run(
                            () => widget.store.saveInvoiceSettings(
                              seconds: int.parse(timeout.text.trim()),
                              configUrl: sourceUrl.text,
                              useManualKey: useManualKey,
                              manualKey: manualKey.text,
                            ),
                            failureMessage:
                                'Could not save settings. Please retry.',
                          );
                          if (saved && context.mounted) {
                            Navigator.pop(context);
                          }
                        },
                  child: BusyLabel(
                    busy: saving,
                    label: saving ? 'Saving...' : 'Save settings',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _GeminiKeyHelpLinks extends StatefulWidget {
  const _GeminiKeyHelpLinks();

  @override
  State<_GeminiKeyHelpLinks> createState() => _GeminiKeyHelpLinksState();
}

class _GeminiKeyHelpLinksState extends State<_GeminiKeyHelpLinks> {
  static final uri = Uri.parse('https://aistudio.google.com/apikey');
  bool opening = false;
  bool failed = false;

  Future<void> open() async {
    setState(() {
      opening = true;
      failed = false;
    });
    var opened = false;
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      // Keep the selectable address available if the device cannot open it.
    }
    if (!mounted) return;
    setState(() {
      opening = false;
      failed = !opened;
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 12),
      SelectableText(uri.toString()),
      const SizedBox(height: 8),
      TextButton.icon(
        onPressed: opening ? null : open,
        icon: const Icon(Icons.open_in_new),
        label: Text(opening ? 'Opening...' : 'Open Google AI Studio'),
      ),
      if (failed)
        Text(
          'Could not open the browser. Copy the link above into your browser.',
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
    ],
  );
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({
    required this.title,
    required this.icon,
    required this.children,
    this.info,
  });
  final String title;
  final IconData icon;
  final Widget? info;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              ?info,
            ],
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    ),
  );
}
