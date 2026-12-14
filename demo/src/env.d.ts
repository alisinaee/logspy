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
