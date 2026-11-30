/**
 * ImportDraftData — 导入草稿实体
 *
 * 移植自 Android `data/entity/ImportDraftEntity.kt` (issue#39)。
 *
 * 草稿由导入流程持有, 直到用户应用或丢弃。payloadJson 对数据库层保持不透明,
 * 让解析器/UI 契约可以继续演进而不需要再改 schema。id 由导入流程提供,
 * 同一草稿的重试与进程重建因此是幂等的。
 */

export interface ImportDraftInit {
  id?: string;
  sourceType?: string;
  sourceUrl?: string;
  payloadJson?: string;
  createdAt?: number;
  updatedAt?: number;
}

export class ImportDraftEntity {
  /** 草稿标识 — 由导入流程生成 */
  id: string = '';
  /** 来源类型 (如 'jw' / 'file') */
  sourceType: string = '';
  /** 来源地址 */
  sourceUrl: string = '';
  /** 导入预览数据快照 JSON */
  payloadJson: string = '';
  createdAt: number = Date.now();
  updatedAt: number = Date.now();

  constructor(init?: ImportDraftInit) {
    if (init) {
      if (init.id !== undefined) this.id = init.id;
      if (init.sourceType !== undefined) this.sourceType = init.sourceType;
      if (init.sourceUrl !== undefined) this.sourceUrl = init.sourceUrl;
      if (init.payloadJson !== undefined) this.payloadJson = init.payloadJson;
      if (init.createdAt !== undefined) this.createdAt = init.createdAt;
      if (init.updatedAt !== undefined) this.updatedAt = init.updatedAt;
    }
  }

  /** 从关系型数据库行构造 */
  static fromRow(row: Record<string, Object>): ImportDraftEntity {
    return new ImportDraftEntity({
      id: (row['id'] as string) || '',
      sourceType: (row['sourceType'] as string) || '',
      sourceUrl: (row['sourceUrl'] as string) || '',
      payloadJson: (row['payloadJson'] as string) || '',
      createdAt: (row['createdAt'] as number) ?? 0,
      updatedAt: (row['updatedAt'] as number) ?? 0
    });
  }
}
