/// Pure-Dart domain models for HUNAU's One-Stop Service Hall (`ehall.hunau.edu.cn`).
library;

/// Service category returned by `/v2/service/portal/filterService/getFilterClassify`.
class EhallClassify {
  const EhallClassify({
    required this.id,
    required this.name,
    required this.displayName,
  });

  final String id;
  final String name;
  final String displayName;

  factory EhallClassify.fromJson(Map<String, dynamic> json) {
    final display = (json['display_name'] ?? json['name'] ?? '').toString().trim();
    return EhallClassify(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? display).toString().trim(),
      displayName: display,
    );
  }
}

/// Responsible department returned by `/v2/service/portal/filterService/getFilterDepartment`.
class EhallDepartment {
  const EhallDepartment({
    required this.id,
    required this.name,
    required this.displayName,
    this.count = 0,
  });

  final String id;
  final String name;
  final String displayName;
  final int count;

  factory EhallDepartment.fromJson(Map<String, dynamic> json) {
    final display = (json['display_name'] ?? json['name'] ?? '').toString().trim();
    final rawCount = json['count'];
    final count = rawCount is num
        ? rawCount.toInt()
        : int.tryParse(rawCount?.toString() ?? '') ?? 0;
    return EhallDepartment(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? display).toString().trim(),
      displayName: display,
      count: count,
    );
  }
}

/// A service item returned by `listHot`, `getServiceCatalogCard`, or `getMobileCatalogById`.
class EhallServiceItem {
  const EhallServiceItem({
    required this.id,
    required this.displayName,
    this.description = '',
    this.serviceForm = '',
    this.isExternalLink = false,
    this.classifyId = '',
    this.classifyName = '',
    this.departmentId = '',
    this.departmentName = '',
    this.iconColor = '',
    this.iconAttachment = '',
    this.totalVisit = 0,
    this.runningTimes = 0,
    this.linkPc = '',
    this.linkWechat = '',
    this.processingTime = '',
    this.attention = '',
    this.openingTime = '',
    this.placeOfAcceptance = '',
    this.telephoneConsultation = '',
    this.serviceSuggest = false,
    this.pinyin = '',
  });

  final String id;
  final String displayName;
  final String description;
  final String serviceForm;
  final bool isExternalLink;
  final String classifyId;
  final String classifyName;
  final String departmentId;
  final String departmentName;
  final String iconColor;
  final String iconAttachment;
  final int totalVisit;
  final int runningTimes;
  final String linkPc;
  final String linkWechat;
  final String processingTime;
  final String attention;
  final String openingTime;
  final String placeOfAcceptance;
  final String telephoneConsultation;
  final bool serviceSuggest;
  final String pinyin;

  /// Best external URL to open when [isExternalLink] is true.
  String get externalUrl => linkWechat.isNotEmpty ? linkWechat : linkPc;

  factory EhallServiceItem.fromJson(Map<String, dynamic> json) {
    final formMap = json['service_form'];
    final formName = formMap is Map
        ? (formMap['name'] ?? formMap['display_name'] ?? '').toString().trim()
        : (formMap ?? '').toString().trim();
    final linkPc = (json['link_pc'] ?? '').toString().trim();
    final linkWechat = (json['link_wechat'] ?? '').toString().trim();
    final isExternal = formName == '外部链接' ||
        (formName.isEmpty && (linkPc.isNotEmpty || linkWechat.isNotEmpty));

    final classifyMap = json['serviceclassify'] ?? json['classify'];
    final classifyId = classifyMap is Map
        ? (classifyMap['id'] ?? '').toString()
        : (classifyMap ?? '').toString();
    final classifyName = classifyMap is Map
        ? (classifyMap['display_name'] ?? classifyMap['name'] ?? '').toString().trim()
        : '';

    final deptMap = json['responsible_department'] ?? json['sponsoring_department'];
    final deptId = deptMap is Map ? (deptMap['id'] ?? '').toString() : '';
    final deptName = deptMap is Map
        ? (deptMap['display_name'] ?? deptMap['name'] ?? '').toString().trim()
        : (deptMap ?? '').toString().trim();

    int parseInt(dynamic v) =>
        v is num ? v.toInt() : int.tryParse(v?.toString() ?? '') ?? 0;

    return EhallServiceItem(
      id: (json['id'] ?? '').toString(),
      displayName: (json['display_name'] ?? json['name'] ?? '').toString().trim(),
      description: (json['description'] ?? '').toString().trim(),
      serviceForm: formName,
      isExternalLink: isExternal,
      classifyId: classifyId,
      classifyName: classifyName,
      departmentId: deptId,
      departmentName: deptName,
      iconColor: (json['icon_color'] ?? '').toString().trim(),
      iconAttachment: (json['iconattachment'] ?? '').toString().trim(),
      totalVisit: parseInt(json['total_visit']),
      runningTimes: parseInt(json['running_times']),
      linkPc: linkPc,
      linkWechat: linkWechat,
      processingTime: (json['processing_time'] ?? '').toString().trim(),
      attention: (json['attention'] ?? '').toString().trim(),
      openingTime: (json['opening_time'] ?? '').toString().trim(),
      placeOfAcceptance: (json['place_of_acceptance'] ?? '').toString().trim(),
      telephoneConsultation:
          (json['telephone_consultation'] ?? '').toString().trim(),
      serviceSuggest: json['service_suggest'] == true,
      pinyin: (json['pinyin'] ?? '').toString().trim(),
    );
  }
}

/// Additional link/guide item shown on a service detail page.
class EhallAdditionalLink {
  const EhallAdditionalLink({
    required this.id,
    required this.title,
    required this.url,
    this.contentType = 'LINK',
  });

  final String id;
  final String title;
  final String url;
  final String contentType;

  factory EhallAdditionalLink.fromJson(Map<String, dynamic> json) {
    final ct = json['content_type'];
    final ctName = ct is Map ? (ct['name'] ?? 'LINK').toString() : 'LINK';
    return EhallAdditionalLink(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? json['display_name'] ?? '').toString().trim(),
      url: (json['url'] ?? '').toString().trim(),
      contentType: ctName,
    );
  }
}

/// Aggregated service detail payload.
class EhallServiceDetail {
  const EhallServiceDetail({
    required this.service,
    required this.hasPermission,
    this.additionalLinks = const [],
  });

  final EhallServiceItem service;
  final bool hasPermission;
  final List<EhallAdditionalLink> additionalLinks;
}

/// Badge counts returned by `/v2/service/portal/hall/indexCount`.
class EhallIndexCount {
  const EhallIndexCount({
    this.myLaunchAll = 0,
    this.myLaunchInhand = 0,
    this.light = false,
  });

  final int myLaunchAll;
  final int myLaunchInhand;
  final bool light;

  factory EhallIndexCount.fromJson(Map<String, dynamic> json) {
    final launch = json['myLaunch'] is Map
        ? Map<String, dynamic>.from(json['myLaunch'] as Map)
        : const <String, dynamic>{};
    int parseInt(dynamic v) =>
        v is num ? v.toInt() : int.tryParse(v?.toString() ?? '') ?? 0;
    return EhallIndexCount(
      myLaunchAll: parseInt(launch['all']),
      myLaunchInhand: parseInt(launch['inhand']),
      light: launch['light'] == true,
    );
  }
}

/// Status bucket for the user's orders list.
enum EhallOrderStatus { ongoing, finished, draft }

/// Generic paginated response from ehall JSON-RPC endpoints.
class EhallPage<T> {
  const EhallPage({
    required this.data,
    required this.pageIndex,
    required this.pageSize,
    required this.totalPage,
    required this.totalRecord,
  });

  final List<T> data;
  final int pageIndex;
  final int pageSize;
  final int totalPage;
  final int totalRecord;

  bool get hasMore => pageIndex < totalPage;
}

/// Summary row for an order returned by `ongoingPage`, `finishPage`, or `officePage`.
class EhallOrderItem {
  const EhallOrderItem({
    required this.id,
    required this.type,
    required this.code,
    required this.title,
    this.serviceCatalogId = '',
    this.serviceCatalogName = '',
    this.flowStatusName = '',
    this.flowStatusDisplayName = '',
    this.nodeId = '',
    this.nodeName = '',
    this.processInstanceId = '',
    this.createTime,
    this.startTime,
    this.closeTime,
    this.spendTime,
    this.processingTime,
    this.iconColor = '',
    this.iconAttachment = '',
  });

  final String id;
  final String type;
  final String code;
  final String title;
  final String serviceCatalogId;
  final String serviceCatalogName;
  final String flowStatusName;
  final String flowStatusDisplayName;
  final String nodeId;
  final String nodeName;
  final String processInstanceId;
  final DateTime? createTime;
  final DateTime? startTime;
  final DateTime? closeTime;
  final String? spendTime;
  final String? processingTime;
  final String iconColor;
  final String iconAttachment;

  factory EhallOrderItem.fromJson(Map<String, dynamic> json) {
    final catalog = json['service_catalog'];
    final catalogId = catalog is Map ? (catalog['id'] ?? '').toString() : '';
    final catalogName = catalog is Map
        ? (catalog['display_name'] ?? catalog['name_path'] ?? '').toString().trim()
        : '';

    final status = json['flow_status'];
    final statusName = status is Map
        ? (status['name'] ?? status['id'] ?? '').toString()
        : (status ?? '').toString();
    final statusDisplay = status is Map
        ? (status['display_name'] ?? statusName).toString().trim()
        : statusName;

    DateTime? parseTime(dynamic v) {
      if (v is num && v > 0) {
        return DateTime.fromMillisecondsSinceEpoch(v.toInt());
      }
      final parsed = int.tryParse(v?.toString() ?? '');
      if (parsed != null && parsed > 0) {
        return DateTime.fromMillisecondsSinceEpoch(parsed);
      }
      return null;
    }

    final rawType = json['type'];
    final typeId = rawType is Map
        ? (rawType['id'] ?? '').toString()
        : (rawType ?? '').toString();
    final rawTitle = (json['dynamic_title'] ?? '').toString().trim();
    return EhallOrderItem(
      id: (json['id'] ?? '').toString(),
      type: typeId,
      code: (json['code'] ?? '').toString(),
      title: rawTitle.isNotEmpty ? rawTitle : catalogName,
      serviceCatalogId: catalogId,
      serviceCatalogName: catalogName,
      flowStatusName: statusName,
      flowStatusDisplayName: statusDisplay,
      nodeId: (json['node_id'] ?? '').toString(),
      nodeName: (json['node_name'] ?? '').toString().trim(),
      processInstanceId: (json['process_instance_id'] ?? '').toString(),
      createTime: parseTime(json['create_time']),
      startTime: parseTime(json['start_time']),
      closeTime: parseTime(json['close_time']),
      spendTime: json['spend_time']?.toString(),
      processingTime: json['processing_time']?.toString(),
      iconColor: (json['icon_color'] ?? '').toString().trim(),
      iconAttachment: (json['iconattachment'] ?? '').toString().trim(),
    );
  }
}

/// One step in the workflow progress bar (`/v2/workorder/processDefine/getProcessPhaseComponent`).
class EhallProcessPhase {
  const EhallProcessPhase({
    required this.displayName,
    required this.state,
  });

  final String displayName;
  final String state;

  factory EhallProcessPhase.fromJson(Map<String, dynamic> json) {
    return EhallProcessPhase(
      displayName: (json['process_phase_display_name'] ??
              json['display_name'] ??
              json['name'] ??
              '')
          .toString()
          .trim(),
      state: (json['state'] ?? '').toString().trim(),
    );
  }
}

/// One day-grouped bucket of activity logs (`/v2/workorder/workorderactivelog/getActiveLog`).
class EhallActiveLogGroup {
  const EhallActiveLogGroup({
    required this.date,
    required this.entries,
  });

  final String date;
  final List<Map<String, dynamic>> entries;

  factory EhallActiveLogGroup.fromJson(Map<String, dynamic> json) {
    final rawData = json['data'];
    final entries = rawData is List
        ? rawData
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList(growable: false)
        : const <Map<String, dynamic>>[];
    return EhallActiveLogGroup(
      date: (json['date'] ?? '').toString().trim(),
      entries: entries,
    );
  }
}

/// Full detail snapshot for a single workorder.
class EhallOrderDetail {
  const EhallOrderDetail({
    required this.id,
    required this.type,
    required this.code,
    required this.title,
    required this.data,
    this.nodeId = '',
    this.phases = const [],
    this.activeLogGroups = const [],
    this.components = const [],
  });

  final String id;
  final String type;
  final String code;
  final String title;
  final Map<String, dynamic> data;
  final String nodeId;
  final List<EhallProcessPhase> phases;
  final List<EhallActiveLogGroup> activeLogGroups;
  final List<EhallFormComponent> components;
}

/// Lookup option returned by `/v2/cmdb/meta/lookup/page`.
class EhallLookupOption {
  const EhallLookupOption({
    required this.id,
    required this.name,
    required this.displayName,
  });

  final String id;
  final String name;
  final String displayName;

  factory EhallLookupOption.fromJson(Map<String, dynamic> json) {
    return EhallLookupOption(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      displayName: (json['display_name'] ?? json['name'] ?? '').toString().trim(),
    );
  }
}

/// Lazy tree node returned by `/v2/cmdb/ci/tree`.
class EhallTreeNode {
  const EhallTreeNode({
    required this.id,
    required this.name,
    required this.displayName,
    this.parentId = '',
    this.isLeaf = true,
    this.idPath = '',
  });

  final String id;
  final String name;
  final String displayName;
  final String parentId;
  final bool isLeaf;
  final String idPath;

  factory EhallTreeNode.fromJson(Map<String, dynamic> json) {
    final parent = json['parent'];
    final parentId = parent is Map
        ? (parent['id'] ?? '').toString()
        : (parent ?? '').toString();
    return EhallTreeNode(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      displayName: (json['display_name'] ?? json['name'] ?? '').toString().trim(),
      parentId: parentId,
      isLeaf: json['is_leaf'] == true,
      idPath: (json['id_path'] ?? '').toString(),
    );
  }
}

/// User candidate returned by `/v2/workorder/orderConfig/getHandlerByDesc`.
class EhallUserCandidate {
  const EhallUserCandidate({
    required this.id,
    required this.displayName,
    this.name = '',
    this.account = '',
    this.departmentName = '',
    this.mobile = '',
    this.telephone = '',
  });

  final String id;
  final String displayName;
  final String name;
  final String account;
  final String departmentName;
  final String mobile;
  final String telephone;

  factory EhallUserCandidate.fromJson(Map<String, dynamic> json) {
    final dept = json['department'];
    final deptName = dept is Map
        ? (dept['display_name'] ?? dept['name'] ?? '').toString().trim()
        : (dept ?? '').toString().trim();
    return EhallUserCandidate(
      id: (json['id'] ?? '').toString(),
      displayName: (json['display_name'] ?? json['name'] ?? '').toString().trim(),
      name: (json['name'] ?? '').toString().trim(),
      account: (json['account'] ?? '').toString().trim(),
      departmentName: deptName,
      mobile: (json['mobile'] ?? '').toString().trim(),
      telephone: (json['telephone'] ?? '').toString().trim(),
    );
  }
}

/// File attachment returned by `/v2/file/upload` or `/v2/file/list`.
class EhallUploadedFile {
  const EhallUploadedFile({
    required this.id,
    required this.instance,
    required this.displayName,
    this.uploadFileName = '',
    this.fileSize = 0,
    this.mimeType = '',
    this.url = '',
    this.thumbnail = '',
    this.createTime,
  });

  final String id;
  final String instance;
  final String displayName;
  final String uploadFileName;
  final int fileSize;
  final String mimeType;
  final String url;
  final String thumbnail;
  final DateTime? createTime;

  factory EhallUploadedFile.fromJson(Map<String, dynamic> json) {
    final rawSize = json['file_size'];
    final size = rawSize is num
        ? rawSize.toInt()
        : int.tryParse(rawSize?.toString() ?? '') ?? 0;
    final rawTs = json['create_time'];
    final ts = rawTs is num ? rawTs.toInt() : int.tryParse(rawTs?.toString() ?? '');
    return EhallUploadedFile(
      id: (json['id'] ?? '').toString(),
      instance: (json['instance'] ?? '').toString(),
      displayName:
          (json['display_name'] ?? json['upload_file_name'] ?? '').toString(),
      uploadFileName: (json['upload_file_name'] ?? '').toString(),
      fileSize: size,
      mimeType: (json['mime_type'] ?? '').toString(),
      url: (json['url'] ?? '').toString(),
      thumbnail: (json['thumbnail'] ?? '').toString(),
      createTime:
          ts != null && ts > 0 ? DateTime.fromMillisecondsSinceEpoch(ts) : null,
    );
  }
}

/// Trigger declaration returned by `/v2/workorder/formRule/getTriggerList`.
class EhallFormTrigger {
  const EhallFormTrigger({
    required this.type,
    required this.param,
  });

  final String type;
  final dynamic param;

  factory EhallFormTrigger.fromJson(Map<String, dynamic> json) {
    return EhallFormTrigger(
      type: (json['type'] ?? '').toString(),
      param: json['param'],
    );
  }
}

/// Parsed field/container definition from `constructData.components`.
class EhallFormComponent {
  const EhallFormComponent({
    required this.id,
    required this.name,
    required this.label,
    required this.editor,
    this.dataType = '',
    this.hidden = false,
    this.readonly = false,
    this.required = false,
    this.referenceType = '',
    this.help = '',
    this.placeholder = '',
    this.maxLength,
    this.userScope = const {},
    this.raw = const {},
  });

  final String id;
  final String name;
  final String label;
  final String editor;
  final String dataType;
  final bool hidden;
  final bool readonly;
  final bool required;
  final String referenceType;
  final String help;
  final String placeholder;
  final int? maxLength;
  final Map<String, dynamic> userScope;
  final Map<String, dynamic> raw;

  EhallFormComponent copyWith({
    bool? hidden,
    bool? readonly,
    bool? required,
  }) {
    return EhallFormComponent(
      id: id,
      name: name,
      label: label,
      editor: editor,
      dataType: dataType,
      hidden: hidden ?? this.hidden,
      readonly: readonly ?? this.readonly,
      required: required ?? this.required,
      referenceType: referenceType,
      help: help,
      placeholder: placeholder,
      maxLength: maxLength,
      userScope: userScope,
      raw: raw,
    );
  }

  /// Editors currently supported natively by the schema-driven form renderer.
  static const Set<String> nativeSupportedEditors = {
    'group',
    'label',
    'text',
    'textarea',
    'integer',
    'phonecode',
    'lookup',
    'radiogroup',
    'checkbox',
    'datepicker',
    'datetimepicker',
    'dayoff',
    'applyuser',
    'reference',
    'referencetree',
    'userselector',
    'upload',
    'photo',
    'formtable',
  };

  bool get isNativelySupported => nativeSupportedEditors.contains(editor);

  factory EhallFormComponent.fromJson(Map<String, dynamic> json) {
    final validate = json['validate'] is Map
        ? Map<String, dynamic>.from(json['validate'] as Map)
        : const <String, dynamic>{};
    final rawMax = validate['maxLength'];
    final maxLength = rawMax is num
        ? rawMax.toInt()
        : int.tryParse(rawMax?.toString() ?? '');
    final userScope = json['userScope'] is Map
        ? Map<String, dynamic>.from(json['userScope'] as Map)
        : const <String, dynamic>{};

    return EhallFormComponent(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      label: (json['label'] ?? '').toString().trim(),
      editor: (json['editor'] ?? '').toString().trim().toLowerCase(),
      dataType: (json['dataType'] ?? '').toString().trim().toUpperCase(),
      hidden: json['hidden'] == true,
      readonly: json['readonly'] == true,
      required: json['required'] == true || validate['required'] == true,
      referenceType: (json['referenceType'] ?? '').toString(),
      help: (json['help'] ?? '').toString().trim(),
      placeholder: (json['placeholder'] ?? '').toString().trim(),
      maxLength: maxLength,
      userScope: userScope,
      raw: Map<String, dynamic>.from(json),
    );
  }
}

/// Form action returned by `/v2/workorder/action/list`.
class EhallFormAction {
  const EhallFormAction({
    required this.id,
    required this.name,
    required this.displayName,
  });

  final String id;
  final String name;
  final String displayName;

  factory EhallFormAction.fromJson(Map<String, dynamic> json) {
    return EhallFormAction(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      displayName: (json['display_name'] ?? json['name'] ?? '').toString().trim(),
    );
  }
}

/// State patch returned by `/v2/workorder/formRule/execute`.
class EhallFieldRulePatch {
  const EhallFieldRulePatch({
    required this.name,
    this.hidden,
    this.readonly,
    this.required,
  });

  final String name;
  final bool? hidden;
  final bool? readonly;
  final bool? required;

  factory EhallFieldRulePatch.fromJson(Map<String, dynamic> json) {
    return EhallFieldRulePatch(
      name: (json['name'] ?? '').toString(),
      hidden: json['hidden'] is bool ? json['hidden'] as bool : null,
      readonly: json['readonly'] is bool ? json['readonly'] as bool : null,
      required: json['required'] is bool ? json['required'] as bool : null,
    );
  }
}

class EhallRulePatch {
  const EhallRulePatch({
    this.fields = const [],
    this.values = const {},
  });

  final List<EhallFieldRulePatch> fields;
  final Map<String, dynamic> values;

  factory EhallRulePatch.fromJson(Map<String, dynamic> json) {
    final rawFields = json['fields'];
    final fields = rawFields is List
        ? rawFields
            .whereType<Map>()
            .map((e) => EhallFieldRulePatch.fromJson(Map<String, dynamic>.from(e)))
            .toList(growable: false)
        : const <EhallFieldRulePatch>[];
    final rawValues = json['values'];
    final values = rawValues is Map
        ? Map<String, dynamic>.from(rawValues)
        : const <String, dynamic>{};
    return EhallRulePatch(fields: fields, values: values);
  }
}

/// Full loaded state for a dynamic ehall workorder form.
class EhallDynamicFormState {
  const EhallDynamicFormState({
    required this.serviceCatalogId,
    required this.hasPermission,
    required this.formId,
    required this.nodeId,
    required this.recordId,
    required this.recordType,
    required this.submitActionId,
    required this.actions,
    required this.components,
    required this.triggers,
    required this.values,
    required this.authUser,
    this.lookups = const {},
    this.relationship = const {},
    this.resolvedLabels = const {},
  });

  final String serviceCatalogId;
  final bool hasPermission;
  final String formId;
  final String nodeId;
  final String recordId;
  final String recordType;
  final String submitActionId;
  final List<EhallFormAction> actions;
  final List<EhallFormComponent> components;
  final List<EhallFormTrigger> triggers;
  final Map<String, dynamic> values;
  final Map<String, dynamic> authUser;
  final Map<String, List<EhallLookupOption>> lookups;

  /// Field auto-fill mapping from `constructData.relationship`, e.g.
  /// `{ "apply_user": { "yyrxm": "display_name", "bm": "department" } }`.
  final Map<String, Map<String, String>> relationship;

  /// Human-readable display labels pre-resolved for `reference` / `referencetree`
  /// fields (keyed by field name).
  final Map<String, String> resolvedLabels;

  /// Returns visible, unsupported editors (if any) so the UI can gracefully
  /// offer a WebView fallback.
  List<EhallFormComponent> get unsupportedVisibleComponents => components
      .where((c) => !c.hidden && !c.isNativelySupported)
      .toList(growable: false);

  /// Applies a server-side [EhallRulePatch] to a copy of the component list and values map.
  ({List<EhallFormComponent> components, Map<String, dynamic> values})
      applyRulePatch(
    EhallRulePatch patch,
    List<EhallFormComponent> currentComponents,
    Map<String, dynamic> currentValues,
  ) {
    final byName = {for (final f in patch.fields) f.name: f};
    final updatedComponents = currentComponents.map((c) {
      final p = byName[c.name];
      if (p == null) return c;
      return c.copyWith(
        hidden: p.hidden,
        readonly: p.readonly,
        required: p.required,
      );
    }).toList(growable: false);
    final updatedValues = <String, dynamic>{...currentValues, ...patch.values};
    return (components: updatedComponents, values: updatedValues);
  }
}

/// Result of submitting a dynamic ehall form via `executeWithValidate`.
class EhallSubmitResult {
  const EhallSubmitResult({
    required this.success,
    required this.message,
    this.fieldErrors = const [],
  });

  final bool success;
  final String message;
  final List<String> fieldErrors;
}
