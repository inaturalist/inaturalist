export interface BlogCategory {
  id: number;
  label: string;
  slug: string;
}

export interface BlogPost {
  id: number;
  title: string;
  path: string;
  published_at: string;
  cover_image_url?: string | null;
  cover_image_alt?: string | null;
  fallback_image_url?: string | null;
  blog_category?: BlogCategory | null;
}

export type Layout = "grid" | "list";

export interface BlogFilters {
  category?: string;
  q?: string;
  tag?: string;
  exclude?: string;
}

export interface BlogPostListProps extends BlogFilters {
  initialPosts: BlogPost[];
  totalEntries: number;
  page?: number;
  perPage?: number;
  categories?: BlogCategory[];
  syncUrl?: "category" | "search";
  showLayoutToggle?: boolean;
  defaultLayout?: Layout;
  showSearch?: boolean;
  showCount?: boolean;
  title?: string;
  browseCategories?: BlogCategory[];
}
