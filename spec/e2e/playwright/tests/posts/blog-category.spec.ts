import { test, expect } from "@playwright/test";
import { app, appMake } from "../../support/on-rails";
import { expectNoHorizontalOverflow } from "../../helpers/overflow.helper";

const CARDS = ".post-list .post-card";
const CHIPS = ".post-list-chips";
const suffix = ( ) => `${Date.now( )}-${Math.random( ).toString( 36 ).slice( 2, 8 )}`;

let CATEGORY_LABEL: string;
let OTHER_LABEL: string;
let categorySlug: string;
let otherSlug: string;

// A worker can rerun this without reimporting the file, so fresh names are made here, not at load.
test.beforeAll( async () => {
  const run = suffix( );
  CATEGORY_LABEL = `Behind the lens ${run}`;
  OTHER_LABEL = `Identifier notes ${run}`;
  await app( "enable_feature_flag", { key: "blog_v2" } );
  const user = await appMake( "create", "user", {} );
  const category = await appMake( "create", "blog_category", { label: CATEGORY_LABEL } ) as Record<string, unknown>;
  const other = await appMake( "create", "blog_category", { label: OTHER_LABEL } ) as Record<string, unknown>;
  categorySlug = category.slug as string;
  otherSlug = other.slug as string;
  const base = { user_id: user.id, parent_type: "Site", parent_id: category.site_id };
  for ( let i = 0; i < 10; i += 1 ) {
    await app( "create_post", { ...base, title: `${CATEGORY_LABEL} post ${i}`, blog_category_id: category.id } );
  }
  await app( "create_post", { ...base, title: `${OTHER_LABEL} post`, blog_category_id: other.id } );
} );

test.describe( "blog category page", () => {
  test( "lists the category's posts and switches category in place", async ( { page } ) => {
    await page.goto( `/blog/category/${categorySlug}` );
    await expect( page.getByRole( "heading", { level: 1 } ) ).toHaveText( CATEGORY_LABEL );
    await expect( page.getByRole( "button", { name: CATEGORY_LABEL } ) ).toHaveAttribute( "aria-pressed", "true" );
    await expect( page.locator( ".post-list-count" ) ).toHaveText( "10 posts" );
    await expect( page.locator( CARDS ) ).toHaveCount( 9 );

    await page.getByRole( "button", { name: OTHER_LABEL } ).click();
    await expect( page.locator( CARDS ) ).toHaveCount( 1 );
    await expect( page.getByRole( "heading", { level: 1 } ) ).toHaveText( OTHER_LABEL );
    expect( new URL( page.url() ).pathname ).toBe( `/blog/category/${otherSlug}` );
  } );

  test( "titles the all view All posts", async ( { page } ) => {
    await page.goto( "/blog/category/all" );
    await expect( page.getByRole( "heading", { level: 1 } ) ).toHaveText( "All posts" );
    await expect( page.getByRole( "button", { name: "All", exact: true } ) ).toHaveAttribute( "aria-pressed", "true" );
  } );
} );

test.describe( "blog category page without JavaScript", () => {
  test.use( { javaScriptEnabled: false } );

  test( "pages with a next page link", async ( { page } ) => {
    await page.goto( `/blog/category/${categorySlug}` );
    await expect( page.locator( CARDS ) ).toHaveCount( 9 );
    await page.getByRole( "link", { name: "Next page" } ).click();
    await expect( page.locator( CARDS ) ).toHaveCount( 1 );
  } );
} );

test.describe( "blog category chips on a phone", () => {
  test.use( { hasTouch: true, isMobile: true, viewport: { width: 390, height: 844 } } );

  test( "stay on one row that scrolls sideways", async ( { page } ) => {
    await page.goto( "/blog/category/all" );
    const metrics = await page.locator( CHIPS ).evaluate( el => ( {
      overflows: el.scrollWidth > el.clientWidth,
      rows: new Set( Array.from( el.children ).map( chip => ( chip as HTMLElement ).offsetTop ) ).size
    } ) );
    expect( metrics.overflows ).toBe( true );
    expect( metrics.rows ).toBe( 1 );
  } );
} );

test.describe( "blog category page layout", () => {
  expectNoHorizontalOverflow( "/blog/category/all", { waitForSelector: ".post-list-island" } );
} );
