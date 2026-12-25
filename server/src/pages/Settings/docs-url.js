/**
 * The docs site shows one page per `#slug`, and jumps to `#slug/anchor`.
 */
export const REFERENCE_SLUG = 'settings-reference';

export const fieldDocHash = (field) =>
  field?.docsAnchor
    ? `#${REFERENCE_SLUG}/${field.docsAnchor}`
    : `#${REFERENCE_SLUG}`;
