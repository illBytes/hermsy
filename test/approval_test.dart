import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/config/app_config.dart';
import 'package:hermes_app/models/approval.dart';
import 'package:hermes_app/services/hermes_client.dart';
import 'package:hermes_app/services/sse_parser.dart';
import 'package:hermes_app/services/voice_service.dart';
import 'package:hermes_app/state/chat_controller.dart';
import 'package:hermes_app/voice/spoken_text.dart';
import 'package:hermes_app/widgets/approval_card.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// What Hermes 0.22 sends on `/v1/chat/completions` when a command needs
/// your OK (`_approval_request_event`).
const _event = {
  'command': 'rm -rf ./build',
  'pattern_key': 'recursive delete',
  'pattern_keys': ['recursive delete'],
  'description': 'recursive delete',
  'allow_permanent': true,
  'allow_session': true,
  'request_id': 'req1',
  'event': 'approval.request',
  'run_id': 'chatcmpl-abc',
  'timestamp': 1.0,
  'session_id': 's1',
  'choices': ['once', 'session', 'always', 'deny'],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('reading approval requests', () {
    test('from the completions stream, not as a completion choice', () {
      final event = mapCompletionsSse(
        SseEvent(event: 'approval.request', data: jsonEncode(_event)),
      );
      expect(event?.kind, HermesEventKind.approval);
      final request = event!.approval!;
      expect(request.runId, 'chatcmpl-abc');
      expect(request.requestId, 'req1');
      expect(request.command, 'rm -rf ./build');
      expect(request.description, 'recursive delete');
      expect(request.choices, ApprovalChoice.values);
      expect(request.status, ApprovalStatus.waiting);
    });

    test('from the session stream', () {
      final event = mapSessionSse(
        SseEvent(event: 'approval.request', data: jsonEncode(_event)),
      );
      expect(event?.approval?.runId, 'chatcmpl-abc');
    });

    test('keeps only answers Hermes offers, ending in deny', () {
      final smartDenied = ApprovalRequest.fromPayload({
        ..._event,
        'choices': ['once', 'deny'],
      })!;
      expect(smartDenied.choices, [ApprovalChoice.once, ApprovalChoice.deny]);

      final odd = ApprovalRequest.fromPayload({
        ..._event,
        'choices': ['deny', 'later', 'once', 'once'],
      })!;
      expect(odd.choices, [ApprovalChoice.once, ApprovalChoice.deny]);

      final none = ApprovalRequest.fromPayload({..._event, 'choices': null})!;
      expect(none.choices, [ApprovalChoice.once, ApprovalChoice.deny]);
    });

    test('without a run id there is nothing to answer', () {
      expect(ApprovalRequest.fromPayload({..._event, 'run_id': ''}), isNull);
      expect(
        mapCompletionsSse(
          SseEvent(
            event: 'approval.request',
            data: jsonEncode({..._event}..remove('run_id')),
          ),
        ),
        isNull,
      );
    });
  });

  group('answering', () {
    test('posts the choice and request id to the run', () async {
      late http.Request sent;
      final client = HermesClient(
        baseUrl: 'https://hermes.example/',
        apiKey: 'k',
        httpClient: MockClient((request) async {
          sent = request;
          return http.Response('{"resolved":1}', 200);
        }),
      );
      await client.answerApproval(
        ApprovalRequest.fromPayload(_event)!,
        ApprovalChoice.session,
      );
      expect(sent.method, 'POST');
      expect(sent.url.path, '/v1/runs/chatcmpl-abc/approval');
      expect(sent.headers['Authorization'], 'Bearer k');
      expect(jsonDecode(sent.body), {'choice': 'session', 'request_id': 'req1'});
    });

    test('a request Hermes stopped waiting for is expired', () async {
      final client = HermesClient(
        baseUrl: 'https://hermes.example',
        apiKey: 'k',
        httpClient: MockClient(
          (_) async => http.Response('{"error":"approval_not_active"}', 409),
        ),
      );
      expect(
        client.answerApproval(
          ApprovalRequest.fromPayload(_event)!,
          ApprovalChoice.once,
        ),
        throwsA(isA<ApprovalExpired>()),
      );
    });
  });

  group('in chat', () {
    late _FakeClient client;

    setUp(() {
      client = _FakeClient();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    ChatController controller() {
      final chat = ChatController(
        config: const AppConfig(baseUrl: 'https://relay.example', apiKey: 'k'),
        client: client,
        voice: _FakeVoice(),
      )..hasAudioApi = true;
      addTearDown(() async {
        await client.stream.close();
        await pumpEventQueue();
        chat.dispose();
      });
      return chat;
    }

    test('waits on the card, sends the answer, then the reply goes on',
        () async {
      final chat = controller();
      final turns = <TurnEvent>[];
      chat.turnEvents.listen(turns.add);
      await chat.send('clean the build');
      client.stream.add(_approval());
      await pumpEventQueue();

      final request = chat.pendingApproval!;
      expect(chat.messages.last.approvals, [request]);
      expect(chat.status, 'Waiting for your OK');
      expect(turns.last.approval, request);

      await chat.answerApproval(request, ApprovalChoice.once);
      expect(client.answers, [(request, ApprovalChoice.once)]);
      expect(request.status, ApprovalStatus.answered);
      expect(chat.pendingApproval, isNull);
      expect(chat.status, 'Hermsy is typing');

      client.stream
        ..add(const HermesStreamEvent(kind: HermesEventKind.delta, text: 'Done.'))
        ..add(const HermesStreamEvent(kind: HermesEventKind.done));
      await pumpEventQueue();
      final reply = chat.messages.last;
      expect(reply.text, 'Done.');
      expect(reply.toolTrail, ['🔐 Allowed once · rm -rf ./build']);
    });

    test('an answer that cannot be sent can be tried again', () async {
      final chat = controller();
      await chat.send('clean the build');
      client.stream.add(_approval());
      await pumpEventQueue();
      final request = chat.pendingApproval!;

      client.failNext = true;
      await chat.answerApproval(request, ApprovalChoice.deny);
      expect(request.status, ApprovalStatus.waiting);
      expect(request.answer, isNull);
      expect(request.error, isNotNull);

      await chat.answerApproval(request, ApprovalChoice.deny);
      expect(request.status, ApprovalStatus.answered);
      expect(request.answer, ApprovalChoice.deny);
      expect(request.error, isNull);
    });

    test('Hermes moving on without an answer expires the card', () async {
      final chat = controller();
      await chat.send('clean the build');
      client.stream.add(_approval());
      await pumpEventQueue();
      final request = chat.pendingApproval!;

      client.stream
        ..add(
          const HermesStreamEvent(
            kind: HermesEventKind.delta,
            text: 'You did not answer, so I left it.',
          ),
        )
        ..add(const HermesStreamEvent(kind: HermesEventKind.done));
      await pumpEventQueue();
      expect(request.status, ApprovalStatus.expired);
      expect(chat.pendingApproval, isNull);
      expect(chat.messages.last.toolTrail, [
        '🔐 Not answered: Hermes stopped waiting · rm -rf ./build',
      ]);

      await chat.answerApproval(request, ApprovalChoice.once);
      expect(client.answers, isEmpty);
    });

    test('a 409 from Hermes expires the card', () async {
      final chat = controller();
      await chat.send('clean the build');
      client.stream.add(_approval());
      await pumpEventQueue();
      final request = chat.pendingApproval!;

      client.expired = true;
      await chat.answerApproval(request, ApprovalChoice.once);
      expect(request.status, ApprovalStatus.expired);
      expect(request.answer, isNull);
    });

    test('the same request twice shows one card', () async {
      final chat = controller();
      await chat.send('clean the build');
      client.stream
        ..add(_approval())
        ..add(_approval());
      await pumpEventQueue();
      expect(chat.messages.last.approvals, hasLength(1));
    });
  });

  group('in a call', () {
    test('yes allows it once, no denies it, anything else asks again', () {
      for (final yes in [
        'Yes',
        'yeah go ahead',
        'Okay.',
        'sure, do it',
        'allow it',
      ]) {
        expect(spokenApproval(yes), ApprovalChoice.once, reason: yes);
      }
      for (final no in [
        'No',
        'no, don\'t do that',
        'Nope.',
        'wait',
        'okay no',
        'cancel it',
        'do not run it',
      ]) {
        expect(spokenApproval(no), ApprovalChoice.deny, reason: no);
      }
      for (final unclear in ['what is it?', 'hmm', '']) {
        expect(spokenApproval(unclear), isNull, reason: unclear);
      }
    });

    test('the question names why, never the command', () {
      final question = approvalQuestion(ApprovalRequest.fromPayload(_event)!);
      expect(question, contains('recursive delete'));
      expect(question, isNot(contains('rm -rf')));
      expect(question, endsWith('Say yes or no.'));
      final plain = approvalQuestion(
        ApprovalRequest.fromPayload({
          ..._event,
          'description': 'pipe remote content to PowerShell (iwr | iex)',
        })!,
      );
      expect(plain, contains('pipe remote content to PowerShell.'));
    });
  });

  group('the card', () {
    Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
      MaterialApp(home: Scaffold(body: child)),
    );

    testWidgets('shows the command and Hermes\'s answers', (tester) async {
      final tapped = <ApprovalChoice>[];
      final request = ApprovalRequest.fromPayload(_event)!;
      await pump(tester, ApprovalCard(request: request, onAnswer: tapped.add));

      expect(find.text('Hermes needs your OK'), findsOneWidget);
      expect(find.text('Recursive delete'), findsOneWidget);
      expect(find.text('rm -rf ./build'), findsOneWidget);
      for (final choice in ApprovalChoice.values) {
        expect(find.text(choice.label), findsOneWidget);
      }
      await tester.tap(find.text('Deny'));
      expect(tapped, [ApprovalChoice.deny]);
    });

    testWidgets('folds into one line once answered', (tester) async {
      final request = ApprovalRequest.fromPayload(_event)!
        ..status = ApprovalStatus.answered
        ..answer = ApprovalChoice.session;
      await pump(tester, ApprovalCard(request: request, onAnswer: (_) {}));

      expect(find.text('Hermes needs your OK'), findsNothing);
      expect(
        find.text('Allowed for this chat · rm -rf ./build'),
        findsOneWidget,
      );
    });
  });
}

HermesStreamEvent _approval() => HermesStreamEvent(
  kind: HermesEventKind.approval,
  approval: ApprovalRequest.fromPayload(_event),
);

class _FakeVoice implements VoiceService {
  final completions = StreamController<void>.broadcast();

  @override
  Stream<void> get onComplete => completions.stream;

  @override
  Future<String> writeSpeechBytes(List<int> bytes, {String? extension}) async =>
      'speech.mp3';

  @override
  bool canPlayExtension(String extension) => true;

  @override
  Future<void> preparePlayback() async {}

  @override
  Future<void> play(String path) async {}

  @override
  Future<void> stopPlayback() async {}

  @override
  void dispose() => completions.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeClient extends HermesClient {
  _FakeClient()
    : super(baseUrl: 'https://relay.example', apiKey: 'k', httpClient: _Offline());

  final stream = StreamController<HermesStreamEvent>();
  final answers = <(ApprovalRequest, ApprovalChoice)>[];
  var failNext = false;
  var expired = false;

  @override
  Stream<HermesStreamEvent> streamCompletions({
    required String message,
    List<String> imagePaths = const [],
    String? systemMessage,
  }) => stream.stream;

  @override
  Future<List<int>> synthesizeSpeech(String text) async => [1, 2, 3];

  @override
  Future<void> answerApproval(
    ApprovalRequest request,
    ApprovalChoice choice,
  ) async {
    if (failNext) {
      failNext = false;
      throw http.ClientException('offline');
    }
    if (expired) {
      throw ApprovalExpired();
    }
    answers.add((request, choice));
  }
}

class _Offline extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    throw http.ClientException('offline');
  }
}
