declare module 'virtual:logspy-docs' {
  export interface DocHeading {
    id: string;
    text: string;
    depth: number;
  }

  export interface DocPage {
    slug: string;
    group: string;
    title: string;
    summary: string;
    html: string;
    headings: DocHeading[];
    plainText: string;
  }

  const docs: DocPage[];
  export default docs;
}

declare module 'virtual:logspy-media' {
  const files: string[];
  export default files;
}

declare module 'virtual:logspy-app' {
  const app: { files: { url: string; size: number; variant?: 'chromium' | 'full' }[] };
  export default app;
}
