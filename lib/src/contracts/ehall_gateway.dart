import '../models/ehall_models.dart';

/// Pure-Dart gateway contract for HUNAU's One-Stop Service Hall (`ehall.hunau.edu.cn`).
abstract interface class EhallGateway {
  /// Returns cached/current authenticated user metadata, establishing a session if needed.
  Future<Map<String, dynamic>> ensureSession({bool forceRefresh = false});

  /// Fetches badge counts shown in the portal (`/v2/service/portal/hall/indexCount`).
  Future<EhallIndexCount> fetchIndexCount();

  /// Fetches hot services (`/v2/service/portal/business/listHot`).
  Future<List<EhallServiceItem>> fetchHotServices();

  /// Fetches available service categories (`/v2/service/portal/filterService/getFilterClassify`).
  Future<List<EhallClassify>> fetchClassifies();

  /// Fetches responsible departments (`/v2/service/portal/filterService/getFilterDepartment`).
  Future<List<EhallDepartment>> fetchDepartments();

  /// Fetches services filtered by [classifyId] or [departmentId].
  /// When both are omitted, fetches across all classifies and deduplicates by id.
  Future<List<EhallServiceItem>> fetchServices({
    String? classifyId,
    String? departmentId,
  });

  /// Checks whether the current user has permission to apply for a service.
  Future<bool> hasPermission(String serviceCatalogId);

  /// Fetches service detail, additional guide links, and current-user permission.
  Future<EhallServiceDetail> fetchServiceDetail(String serviceCatalogId);

  /// Fetches a page of the user's orders for [status].
  Future<EhallPage<EhallOrderItem>> fetchOrders({
    required EhallOrderStatus status,
    int pageIndex = 1,
    int pageSize = 20,
    String query = '',
  });

  /// Fetches full detail snapshot, workflow phases, and activity logs for an order.
  Future<EhallOrderDetail> fetchOrderDetail({
    required String orderId,
    required String orderType,
    String processInstanceId = '',
  });

  /// Loads a dynamic workorder form schema, triggers, lookups, and initial rule patch.
  Future<EhallDynamicFormState> loadDynamicForm(String serviceCatalogId);

  /// Calls `/v2/workorder/formRule/execute` and returns the state patch.
  Future<EhallRulePatch> executeFormRule({
    required String formId,
    required String triggerType,
    required dynamic triggerParam,
    required Map<String, dynamic> data,
  });

  /// Fetches lookup options for a `lookup` or `radiogroup` component.
  Future<List<EhallLookupOption>> fetchLookupOptions(
    String lookupTypeId, {
    int pageSize = 50,
  });

  /// Resolves display names for CI instance IDs via `/v2/cmdb/ci/list`.
  Future<Map<String, String>> fetchCiDisplayNames({
    required String ciTypeId,
    required List<String> ids,
  });

  /// Lazily loads child nodes for a `referencetree` component.
  Future<List<EhallTreeNode>> fetchTreeChildren({
    required String ciTypeId,
    required String parentId,
  });

  /// Searches user candidates for a `userselector` component.
  Future<EhallPage<EhallUserCandidate>> fetchUserCandidates({
    required Map<String, dynamic> workOrderData,
    required Map<String, dynamic> userScope,
    String query = '',
    int pageIndex = 1,
    int pageSize = 20,
  });

  /// Lists uploaded files for a form field instance (`"<recordId>-<fieldName>"`).
  Future<List<EhallUploadedFile>> listUploadedFiles(String instance);

  /// Uploads an attachment for a form field instance.
  Future<EhallUploadedFile> uploadAttachment({
    required String instance,
    required String filename,
    required List<int> bytes,
    String? contentType,
  });

  /// Fetches child field schema for a `formtable` sub-table component.
  Future<List<EhallFormComponent>> fetchFormTableSchema(String childCiTypeId);

  /// Lists existing rows for a `formtable` sub-table component.
  Future<List<Map<String, dynamic>>> fetchFormTableRows({
    required String recordId,
    required String fieldName,
    required String relationTypeId,
  });

  /// Saves rows for a `formtable` sub-table component and returns saved row IDs.
  Future<Map<String, List<String>>> saveFormTableRows({
    required String recordType,
    required String recordId,
    required Map<String, List<Map<String, dynamic>>> tables,
  });

  /// Deletes an uploaded attachment by file id (`/v2/file/deleteById`).
  Future<bool> deleteAttachment(String fileId);

  /// Submits a dynamic workorder form via `/v2/workorder/action/executeWithValidate`.
  Future<EhallSubmitResult> submitDynamicForm({
    required EhallDynamicFormState formState,
    required Map<String, dynamic> payload,
    String? actionId,
  });
}
