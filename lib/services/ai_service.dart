import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:ell_ena/services/supabase_service.dart';
import 'package:ell_ena/services/meeting_formatter.dart';

/// User cognitive energy levels for PulseSync task matching.
enum EnergyLevel { high, medium, calm }

extension EnergyLevelExtension on EnergyLevel {
  String get label {
    switch (this) {
      case EnergyLevel.high:
        return 'High';
      case EnergyLevel.medium:
        return 'Medium';
      case EnergyLevel.calm:
        return 'Calm';
    }
  }

  String get subtitle {
    switch (this) {
      case EnergyLevel.high:
        return 'Deep work & complex problem solving';
      case EnergyLevel.medium:
        return 'Steady progress & collaboration';
      case EnergyLevel.calm:
        return 'Light tasks & quick wins';
    }
  }

  String get cognitiveLoadKey {
    switch (this) {
      case EnergyLevel.high:
        return 'high';
      case EnergyLevel.medium:
        return 'medium';
      case EnergyLevel.calm:
        return 'calm';
    }
  }
}

class AIService {
  static final AIService _instance = AIService._internal();
  final String _apiUrl = 'https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent';
  String? _apiKey;
  bool _isInitialized = false;
  late final SupabaseService _supabaseService;
  
  factory AIService() {
    return _instance;
  }
  
  AIService._internal() {
    _supabaseService = SupabaseService();
  }
  
  bool get isInitialized => _isInitialized;
  
  Future<void> initialize() async {
    if (_isInitialized) return;
    
    try {
      // Load API key from .env file
      await dotenv.load().catchError((e) {
        debugPrint('Error loading .env file: $e');
      });
      
      _apiKey = dotenv.env['GEMINI_API_KEY'];
      
      if (_apiKey == null || _apiKey!.isEmpty) {
        throw Exception('Missing Gemini API key. Please check your .env file.');
      }
      
      // Initialize Supabase service if not already initialized
      if (!_supabaseService.isInitialized) {
        await _supabaseService.initialize();
      }
      
      _isInitialized = true;
      debugPrint('AI Service initialized successfully');
    } catch (e) {
      debugPrint('Error initializing AI Service: $e');
      rethrow;
    }
  }
  
  // Function to generate a chat response
  Future<Map<String, dynamic>> generateChatResponse(
    String userMessage, 
    List<Map<String, String>> chatHistory,
    List<Map<String, dynamic>> teamMembers, {
    List<Map<String, dynamic>> userTasks = const [],
    List<Map<String, dynamic>> userTickets = const [],
  }) async {
    if (!_isInitialized) {
      await initialize();
    }
    
    // Check if the message is asking about meetings
    bool isMeetingQuery = _isMeetingRelatedQuery(userMessage);
    String meetingContext = "";
    
    // If it's a meeting query, retrieve relevant meeting summaries
    if (isMeetingQuery) {
      final meetingSummaries = await getRelevantMeetingSummaries(userMessage);
      
      if (meetingSummaries.isNotEmpty) {
        meetingContext = "\nRelevant meeting information:\n\n";
        meetingContext += MeetingFormatter.formatMeetingSummaries(meetingSummaries);
      }
    }
    
    try {
      // Define function declarations for the model
      final List<Map<String, dynamic>> functionDeclarations = [
        {
          "name": "create_task",
          "description": "Create a new task in the system",
          "parameters": {
            "type": "object",
            "properties": {
              "title": {
                "type": "string",
                "description": "The title of the task"
              },
              "description": {
                "type": "string",
                "description": "The description of the task"
              },
              "due_date": {
                "type": "string",
                "description": "The due date of the task in ISO format (YYYY-MM-DD)"
              },
              "assigned_to": {
                "type": "string",
                "description": "The user ID to assign the task to"
              }
            },
            "required": ["title"]
          }
        },
        {
          "name": "create_ticket",
          "description": "Create a new support ticket in the system",
          "parameters": {
            "type": "object",
            "properties": {
              "title": {
                "type": "string",
                "description": "The title of the ticket"
              },
              "description": {
                "type": "string",
                "description": "The description of the ticket"
              },
              "priority": {
                "type": "string",
                "enum": ["low", "medium", "high", "critical"],
                "description": "The priority level of the ticket"
              },
              "category": {
                "type": "string",
                "enum": ["Bug", "Feature Request", "UI/UX", "Performance", "Documentation", "Security", "Other"],
                "description": "The category of the ticket"
              },
              "assigned_to": {
                "type": "string",
                "description": "The user ID to assign the ticket to"
              }
            },
            "required": ["title", "priority", "category"]
          }
        },
        {
          "name": "create_meeting",
          "description": "Schedule a new meeting",
          "parameters": {
            "type": "object",
            "properties": {
              "title": {
                "type": "string",
                "description": "The title of the meeting"
              },
              "description": {
                "type": "string",
                "description": "The description of the meeting"
              },
              "meeting_date": {
                "type": "string",
                "description": "The date and time of the meeting in ISO format (YYYY-MM-DDTHH:MM:SS)"
              },
              "meeting_url": {
                "type": "string",
                "description": "The URL for the virtual meeting (optional)"
              }
            },
            "required": ["title", "meeting_date"]
          }
        },
        {
          "name": "query_tasks",
          "description": "Query tasks based on filters",
          "parameters": {
            "type": "object",
            "properties": {
              "status": {
                "type": "string",
                "enum": ["todo", "in_progress", "completed", "all"],
                "description": "Filter tasks by status"
              },
              "due_date": {
                "type": "string",
                "description": "Filter tasks by due date (YYYY-MM-DD)"
              },
              "assigned_to_me": {
                "type": "boolean",
                "description": "Filter tasks assigned to the current user"
              },
              "assigned_to_team_member": {
                "type": "string",
                "description": "Filter tasks assigned to a specific team member (by name or ID)"
              }
            }
          }
        },
        {
          "name": "query_tickets",
          "description": "Query tickets based on filters",
          "parameters": {
            "type": "object",
            "properties": {
              "status": {
                "type": "string",
                "enum": ["open", "in_progress", "resolved", "closed", "all"],
                "description": "Filter tickets by status"
              },
              "priority": {
                "type": "string",
                "enum": ["low", "medium", "high", "critical", "all"],
                "description": "Filter tickets by priority"
              },
              "assigned_to_me": {
                "type": "boolean",
                "description": "Filter tickets assigned to the current user"
              },
              "assigned_to_team_member": {
                "type": "string",
                "description": "Filter tickets assigned to a specific team member (by name or ID)"
              }
            }
          }
        },
        {
          "name": "modify_item",
          "description": "Modify an existing task, ticket, or meeting",
          "parameters": {
            "type": "object",
            "properties": {
              "item_type": {
                "type": "string",
                "enum": ["task", "ticket", "meeting"],
                "description": "The type of item to modify"
              },
              "item_id": {
                "type": "string",
                "description": "The ID of the item to modify"
              },
              "title": {
                "type": "string",
                "description": "The new title for the item (if changing)"
              },
              "description": {
                "type": "string",
                "description": "The new description for the item (if changing)"
              },
              "status": {
                "type": "string",
                "description": "The new status for the item (if changing)"
              },
              "due_date": {
                "type": "string",
                "description": "The new due date for a task (if changing) in ISO format (YYYY-MM-DD)"
              },
              "priority": {
                "type": "string",
                "enum": ["low", "medium", "high", "critical"],
                "description": "The new priority level for a ticket (if changing)"
              },
              "meeting_date": {
                "type": "string",
                "description": "The new date and time for a meeting (if changing) in ISO format (YYYY-MM-DDTHH:MM:SS)"
              },
              "assigned_to": {
                "type": "string",
                "description": "The user ID to reassign the item to (if changing)"
              }
            },
            "required": ["item_type", "item_id"]
          }
        }
      ];

      // Create the contents array with chat history
      final List<Map<String, dynamic>> contents = [];
      
      // Create team member context for the model
      String teamMemberContext = "Available team members:\n";
      for (var member in teamMembers) {
        teamMemberContext += "- ${member['full_name']} (${member['role']}): ${member['id']}\n";
      }
      
      // Create task context if available
      String taskContext = "";
      if (userTasks.isNotEmpty) {
        taskContext = "\nCurrent user's tasks:\n";
        for (var task in userTasks) {
          String dueDate = task['due_date'] != null 
              ? DateFormat('yyyy-MM-dd').format(DateTime.parse(task['due_date']))
              : "No due date";
          
          String status = task['status'] ?? 'todo';
          taskContext += "- ${task['title']} (Status: $status, Due: $dueDate, ID: ${task['id']})\n";
        }
      }
      
      // Create ticket context if available
      String ticketContext = "";
      if (userTickets.isNotEmpty) {
        ticketContext = "\nCurrent user's tickets:\n";
        for (var ticket in userTickets) {
          String priority = ticket['priority'] ?? 'medium';
          String status = ticket['status'] ?? 'open';
          ticketContext += "- ${ticket['title']} (Status: $status, Priority: $priority, ID: ${ticket['id']})\n";
        }
      }
      
      // Add system message as the first message with role "model"
      contents.add({
        "role": "model",
        "parts": [
          {
            "text": "You are a helpful assistant for a team collaboration app called Ell-ena. You can help users create and manage tasks, tickets, and schedule meetings. When appropriate, call the relevant function to help users.\n\n" +
                    "Current date: ${DateFormat('yyyy-MM-dd').format(DateTime.now())}\n\n" +
                    "$teamMemberContext\n" +
                    "$taskContext" +
                    "$ticketContext\n" +
                    "$meetingContext\n" +
                    "Guidelines for tasks, tickets, and meetings:\n" +
                    "1. Create descriptive, clear titles that summarize the purpose - be specific and professional (e.g., 'Bug Fixes Discussion' instead of just 'Meeting')\n" +
                    "2. Always provide detailed descriptions with all relevant information, even if the user doesn't explicitly provide it\n" +
                    "3. When users mention dates like 'tomorrow', 'next week', etc., convert them to proper ISO format (YYYY-MM-DD for tasks, YYYY-MM-DDTHH:MM:SS for meetings)\n" +
                    "4. For tickets, choose the appropriate priority and category based on the request context\n" +
                    "5. If the user doesn't specify who to assign the task/ticket to, leave it unassigned\n" +
                    "6. If the user mentions a team member by name, assign it to that person - be attentive to names mentioned in the request\n" +
                    "7. When users ask about tasks assigned to specific team members (e.g., 'tasks assigned to Aarav'), use query_tasks with assigned_to_team_member parameter\n" +
                    "8. When users ask about their own tasks, use query_tasks with assigned_to_me=true\n" +
                    "9. When users ask to modify existing items, use the modify_item function\n" +
                    "10. Be proactive in suggesting appropriate actions based on user requests\n" +
                    "11. For meetings, always set appropriate titles and descriptions based on the context, even if minimal information is provided\n" +
                    "12. Be very attentive to team member names in requests to ensure proper assignment and querying"
          }
        ]
      });
      
      // Add chat history
      for (var message in chatHistory) {
        String role = message["role"] ?? "user";
        // Ensure role is either "user" or "model", not "system"
        if (role != "user" && role != "model") {
          role = "user";
        }
        
        contents.add({
          "role": role,
          "parts": [
            {
              "text": message["content"] ?? ""
            }
          ]
        });
      }
      
      // Add the current user message
      contents.add({
        "role": "user",
        "parts": [
          {
            "text": userMessage
          }
        ]
      });
      
      // Create the request body
      final Map<String, dynamic> requestBody = {
        "contents": contents,
        "tools": [
          {
            "functionDeclarations": functionDeclarations
          }
        ],
        "toolConfig": {
          "functionCallingConfig": {
            "mode": "AUTO"
          }
        },
        "generationConfig": {
          "temperature": 0.7,
          "maxOutputTokens": 1024
        }
      };
      
      // Log the request for debugging
      debugPrint('Sending chat request to Gemini API: ${jsonEncode(requestBody)}');
      
      // Make the API request
      final response = await http.post(
        Uri.parse('$_apiUrl?key=$_apiKey'),
        headers: {
          'Content-Type': 'application/json',
        },
        body: jsonEncode(requestBody),
      );
      
      if (response.statusCode == 200) {
        final responseData = jsonDecode(response.body);
        
        // Check if the response contains a function call
        final candidates = responseData['candidates'] as List<dynamic>;
        if (candidates.isNotEmpty) {
          final content = candidates[0]['content'];
          final parts = content['parts'] as List<dynamic>;
          
          for (var part in parts) {
            if (part.containsKey('functionCall')) {
              final functionCall = part['functionCall'];
              final functionName = functionCall['name'];
              final arguments = functionCall['args'];
              
              return {
                'type': 'function_call',
                'function_name': functionName,
                'arguments': arguments,
                'raw_response': jsonEncode(responseData),
              };
            }
          }
          
          // If no function call is detected, return as regular message
          return {
            'type': 'message',
            'content': candidates[0]['content']['parts'][0]['text'] ?? '',
          };
        }
        
        return {
          'type': 'error',
          'content': 'No response generated',
        };
      } else {
        debugPrint('Error from Gemini API: ${response.statusCode} ${response.body}');
        return {
          'type': 'error',
          'content': 'Sorry, I encountered an error while processing your request.',
        };
      }
    } catch (e) {
      debugPrint('Error generating chat response: $e');
      return {
        'type': 'error',
        'content': 'Sorry, I encountered an error while processing your request.',
      };
    }
  }
  
  // Function to handle tool responses
  Future<String> handleToolResponse({
    required String functionName,
    required Map<String, dynamic> arguments,
    required String rawResponse,
    required Map<String, dynamic> result,
  }) async {
    if (!_isInitialized) {
      await initialize();
    }
    
    try {
      // Parse the raw response for debugging purposes
      jsonDecode(rawResponse);
      
      // Create the contents array for the follow-up request
      final List<Map<String, dynamic>> contents = [];
      
      // Add a system message first to provide context
      contents.add({
        "role": "model",
        "parts": [
          {
            "text": "You are a helpful assistant for a team collaboration app. You help users manage tasks, tickets, and meetings."
          }
        ]
      });
      
      // Add a user message to establish context
      contents.add({
        "role": "user",
        "parts": [
          {
            "text": "I'd like to ${functionName.replaceAll('_', ' ')}"
          }
        ]
      });
      
      // Add the original model response with the function call
      contents.add({
        "role": "model",
        "parts": [
          {
            "functionCall": {
              "name": functionName,
              "args": arguments
            }
          }
        ]
      });
      
      // Add the function response as a user turn
      contents.add({
        "role": "user",
        "parts": [
          {
            "functionResponse": {
              "name": functionName,
              "response": {
                "content": result
              }
            }
          }
        ]
      });
      
      // Create the request body
      final Map<String, dynamic> requestBody = {
        "contents": contents,
        "generationConfig": {
          "temperature": 0.7,
          "maxOutputTokens": 512
        }
      };
      
      // Log the request for debugging
      debugPrint('Sending request to Gemini API: ${jsonEncode(requestBody)}');
      
      // Make the API request
      final response = await http.post(
        Uri.parse('$_apiUrl?key=$_apiKey'),
        headers: {
          'Content-Type': 'application/json',
        },
        body: jsonEncode(requestBody),
      );
      
      if (response.statusCode == 200) {
        final responseData = jsonDecode(response.body);
        final candidates = responseData['candidates'] as List<dynamic>;
        if (candidates.isNotEmpty) {
          return candidates[0]['content']['parts'][0]['text'] ?? 'Function executed successfully.';
        }
        return 'Function executed successfully.';
      } else {
        debugPrint('Error from Gemini API: ${response.statusCode} ${response.body}');
        return 'Function executed successfully.';
      }
    } catch (e) {
      debugPrint('Error handling tool response: $e');
      return 'Function executed successfully.';
    }
  }
  
// Function to get relevant meeting summaries for a query (vector search only)
Future<List<Map<String, dynamic>>> getRelevantMeetingSummaries(String query) async {
  if (!_isInitialized) {
    await initialize();
  }

  print("👉 getRelevantMeetingSummaries() called with query: $query");

  try {
    // Step 1: Queue the embedding request and get the response ID
    final respIdResponse = await _supabaseService.client.rpc(
      'queue_embedding',
      params: {
        'query_text': query,
      },
    );

    final respId = respIdResponse as int;
    print("👉 Embedding queued with response ID: $respId");

    // Step 2: Fetch meetings using the resp_id
    final response = await _supabaseService.client.rpc(
      'search_meeting_summaries_by_resp_id',
      params: {
        'resp_id': respId,
        'match_count': 2,
      },
    );

    print("👉 Got search results using response ID: $respId");

    if (response is List) {
      final meetings = List<Map<String, dynamic>>.from(response);

      for (var meeting in meetings) {
        print("Meeting: ${meeting['title']} - Date: ${meeting['meeting_date']}");
        if (meeting.containsKey('similarity')) {
          print("Similarity: ${meeting['similarity']}");
        }
        if (meeting.containsKey('debug_info')) {
          print("Debug info: ${meeting['debug_info']}");
        }
      }

      return meetings;
    } else {
      print("👉 No relevant meetings found or invalid response format");
      return [];
    }
  } catch (e, st) {
    debugPrint('Error getting relevant meeting summaries: $e\n$st');
    return [];
  }
}

  // Helper method to detect if a query is meeting-related
  bool _isMeetingRelatedQuery(String query) {
    final meetingKeywords = [
      'meeting', 'meetings', 'call', 'discussion', 'talked about', 
      'said in', 'mentioned in', 'last meeting', 'previous meeting',
      'summary', 'minutes', 'transcript', 'recording', 'spoke about', 'last meet', 'previous meeting',
      'last call', 'previous call', 'last discussion', 'previous discussion', 'last talked about', 'previous talked about',
      'last mentioned in', 'previous mentioned in', 'last spoke about', 'previous spoke about', 'last discussed', 'previous discussed','meeting', 'meet', 'call', 'discussion', 'talked about', 
      'said in', 'mentioned in', 'last meeting', 'previous meeting',
      'summary', 'minutes', 'transcript', 'recording', 'spoke about', 'last meet', 'previous meeting',
      'last call', 'previous call', 'last discussion', 'previous discussion', 'last talked about', 'previous talked about',
      'last mentioned in', 'previous mentioned in', 'last spoke about', 'previous spoke about', 'last discussed', 'previous discussed','meeting', 'meet', 'call', 'discussion', 'talked about', 
      'said in', 'mentioned in', 'last meeting', 'previous meeting',
      'summary', 'minutes', 'transcript', 'recording', 'spoke about', 'last meet', 'previous meeting',
    ];
    
    final queryLower = query.toLowerCase();
    return meetingKeywords.any((keyword) => queryLower.contains(keyword));
  }

  /// Ranks and filters actionable tasks to match the user's [energy] state.
  ///
  /// Uses Gemini NLU when initialized and falls back to [rankTasksByEnergyHeuristic]
  /// when offline, uninitialized, or on API error.
  Future<List<Map<String, dynamic>>> matchTasksByEnergy(
    List<Map<String, dynamic>> tasks,
    EnergyLevel energy,
  ) async {
    final heuristicRanked = rankTasksByEnergyHeuristic(tasks, energy);
    if (heuristicRanked.isEmpty ||
        !_isInitialized ||
        _apiKey == null ||
        _apiKey!.isEmpty) {
      return heuristicRanked;
    }

    try {
      final compactTasks = heuristicRanked
          .take(25)
          .map((t) => {
                'id': t['id']?.toString() ?? '',
                'title': t['title']?.toString() ?? '',
                'description': (t['description']?.toString() ?? '').length > 160
                    ? t['description'].toString().substring(0, 160)
                    : (t['description']?.toString() ?? ''),
                'status': t['status']?.toString() ?? 'todo',
              })
          .toList();

      final prompt = '''
You are a productivity assistant. Classify each task's cognitive load as "high", "medium", or "calm", then order the task IDs best-fit-first for a user currently in "${energy.cognitiveLoadKey}" energy state (${energy.subtitle}).
Return ONLY a valid JSON array of objects with keys "id" and "cognitive_load" ("high" | "medium" | "calm").
Tasks: ${jsonEncode(compactTasks)}
''';

      final response = await http
          .post(
            Uri.parse('$_apiUrl?key=$_apiKey'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'contents': [
                {
                  'role': 'user',
                  'parts': [
                    {'text': prompt}
                  ],
                }
              ],
              'generationConfig': {
                'temperature': 0.2,
                'maxOutputTokens': 512,
                'responseMimeType': 'application/json',
              },
            }),
          )
          .timeout(const Duration(seconds: 8));

      if (response.statusCode != 200) {
        return heuristicRanked;
      }

      final responseData = jsonDecode(response.body) as Map<String, dynamic>;
      final candidates = responseData['candidates'] as List<dynamic>?;
      if (candidates == null || candidates.isEmpty) {
        return heuristicRanked;
      }

      final text =
          candidates[0]['content']?['parts']?[0]?['text'] as String? ?? '';
      final parsed = _extractJsonArray(text);
      if (parsed == null || parsed.isEmpty) {
        return heuristicRanked;
      }

      final taskById = <String, Map<String, dynamic>>{
        for (final t in heuristicRanked)
          if (t['id'] != null) t['id'].toString(): Map<String, dynamic>.from(t),
      };

      final ordered = <Map<String, dynamic>>[];
      final seenIds = <String>{};

      for (final item in parsed) {
        if (item is! Map) continue;
        final id = item['id']?.toString();
        if (id == null || !taskById.containsKey(id) || seenIds.contains(id)) {
          continue;
        }
        seenIds.add(id);
        final taskCopy = taskById[id]!;
        final load = item['cognitive_load']?.toString().toLowerCase();
        if (load == 'high' || load == 'medium' || load == 'calm') {
          taskCopy['cognitive_load'] = load;
        }
        ordered.add(taskCopy);
      }

      // Append any remaining actionable tasks not returned by the model.
      for (final t in heuristicRanked) {
        final id = t['id']?.toString();
        if (id == null || !seenIds.contains(id)) {
          ordered.add(t);
        }
      }

      return ordered;
    } catch (e) {
      debugPrint('Energy matching fallback to heuristic: $e');
      return heuristicRanked;
    }
  }

  /// Deterministic local ranking by cognitive load so energy matching works
  /// instantaneously and offline without requiring a Gemini API round-trip.
  List<Map<String, dynamic>> rankTasksByEnergyHeuristic(
    List<Map<String, dynamic>> tasks,
    EnergyLevel energy,
  ) {
    final actionable = tasks
        .where((t) => t['status'] != 'completed')
        .map((t) => Map<String, dynamic>.from(t))
        .toList();

    for (final task in actionable) {
      task['cognitive_load'] = _estimateCognitiveLoad(task).cognitiveLoadKey;
    }

    int distanceFromTarget(String loadKey) {
      final order = {'calm': 0, 'medium': 1, 'high': 2};
      final target = order[energy.cognitiveLoadKey] ?? 1;
      final current = order[loadKey] ?? 1;
      return (current - target).abs();
    }

    actionable.sort((a, b) {
      final distA = distanceFromTarget(a['cognitive_load'] as String);
      final distB = distanceFromTarget(b['cognitive_load'] as String);
      if (distA != distB) return distA.compareTo(distB);

      // Prefer in_progress tasks slightly when distance is tied.
      final inProgA = a['status'] == 'in_progress' ? 0 : 1;
      final inProgB = b['status'] == 'in_progress' ? 0 : 1;
      return inProgA.compareTo(inProgB);
    });

    return actionable;
  }

  EnergyLevel _estimateCognitiveLoad(Map<String, dynamic> task) {
    final title = (task['title'] ?? '').toString().toLowerCase();
    final desc = (task['description'] ?? '').toString().toLowerCase();
    final text = '$title $desc';

    const highKeywords = [
      'architect',
      'design',
      'debug',
      'refactor',
      'migrate',
      'security',
      'implement',
      'optimize',
      'integrate',
      'analysis',
      'strategy',
      'review',
    ];
    const calmKeywords = [
      'update',
      'reply',
      'email',
      'note',
      'check',
      'clean',
      'organize',
      'read',
      'schedule',
      'confirm',
      'ping',
      'rename',
    ];

    int score = 0;
    for (final kw in highKeywords) {
      if (text.contains(kw)) score += 2;
    }
    for (final kw in calmKeywords) {
      if (text.contains(kw)) score -= 2;
    }
    if (desc.length > 140) score += 1;
    if (desc.length < 30 && title.length < 35) score -= 1;

    if (score >= 2) return EnergyLevel.high;
    if (score <= -1) return EnergyLevel.calm;
    return EnergyLevel.medium;
  }

  List<dynamic>? _extractJsonArray(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) return decoded;
    } catch (_) {
      final start = raw.indexOf('[');
      final end = raw.lastIndexOf(']');
      if (start != -1 && end > start) {
        try {
          final decoded = jsonDecode(raw.substring(start, end + 1));
          if (decoded is List) return decoded;
        } catch (_) {}
      }
    }
    return null;
  }

  /// Generates a brief, encouraging completion quote for Focus Mode.
  Future<String> generateFocusEncouragement(
    String taskTitle,
    EnergyLevel energy,
  ) async {
    const fallbackQuotes = {
      EnergyLevel.high: [
        'Deep work paid off — one big win locked in!',
        'Strong focus! You tackled a heavy lift with clarity.',
      ],
      EnergyLevel.medium: [
        'Steady momentum builds great days. Nicely done!',
        'Another step forward — your consistency is shining.',
      ],
      EnergyLevel.calm: [
        'Gentle progress is still progress. Well done!',
        'Small wins clear the path — take a calm breath.',
      ],
    };

    final quotes = fallbackQuotes[energy]!;
    final fallback = quotes[taskTitle.length % quotes.length];

    if (!_isInitialized || _apiKey == null || _apiKey!.isEmpty) {
      return fallback;
    }

    try {
      final response = await http
          .post(
            Uri.parse('$_apiUrl?key=$_apiKey'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'contents': [
                {
                  'role': 'user',
                  'parts': [
                    {
                      'text':
                          'Write one short, warm, encouraging sentence (max 14 words) celebrating completing the task "$taskTitle" in a ${energy.label.toLowerCase()} energy state.'
                    }
                  ],
                }
              ],
              'generationConfig': {
                'temperature': 0.8,
                'maxOutputTokens': 60,
              },
            }),
          )
          .timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final text = data['candidates']?[0]?['content']?['parts']?[0]?['text']
            ?.toString()
            .trim();
        if (text != null && text.isNotEmpty) {
          return text;
        }
      }
    } catch (e) {
      debugPrint('Encouragement fallback: $e');
    }
    return fallback;
  }
}