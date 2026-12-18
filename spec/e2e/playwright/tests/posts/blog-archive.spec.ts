import { test, expect } from "@playwright/test";
import { app, appMake } from "../../support/on-rails";
import { expectNoHorizontalOverflow } from "../../helpers/overflow.helper";

const YEAR = new Date( ).getFullYear( );
let TITLE: string;

// A worker can rerun this without reimporting the file, so fresh names are made here, not at load.
test.beforeAll( async () => {
  TITLE = `Archived riverweeds ${Date.now( )}-${Math.random( ).toString( 36 ).slice( 2, 8 )}`;
  await app( "enable_feature_flag", { key: "blog_v2" } );
  const user = await appMake( "create", "user", {} ) as Record<string, unknown>;
  const category = await appMake( "create", "blog_category", { label: `Archive ${TITLE}` } ) as Record<string, unknown>;
  const base = { user_id: user.id, parent_type: "Site", parent_id: category.site_id };
  await app( "create_post", { ...base, title: TITLE } );
  for ( let i = 1; i <= 8; i += 1 ) {
    await app( "create_post", { ...base, published_at: `${YEAR - i * 2}-06-01T12:00:00Z` } );
  }
} );

test.describe( "blog year archive", () => {
  test( "is where View blog archive leads", async ( { page } ) => {
    await page.goto( "/blog" );
    await page.getByRole( "link", { name: "View blog archive" } ).click();
    await expect( page ).toHaveURL( new RegExp( `/blog/archives/${YEAR}$` ) );
    await expect( page.getByRole( "heading", { level: 1 } ) ).toHaveText( "Blog archive" );
    await expect( page.locator( ".post-list-chips a[aria-current='page']" ) ).toHaveText( String( YEAR ) );
    await expect( page.locator( ".blog-archive__month h2" ).first() ).toContainText( String( YEAR ) );
    await expect( page.getByRole( "link", { name: new RegExp( TITLE ) } ) ).toBeVisible();
  } );
} );

test.describe( "blog year archive on a phone", () => {
  test.use( { hasTouch: true, isMobile: true, viewport: { width: 390, height: 844 } } );

  test( "keeps the year chips on one row that scrolls sideways", async ( { page } ) => {
    await page.goto( `/blog/archives/${YEAR}` );
    const metrics = await page.locator( ".post-list-chips" ).evaluate( el => ( {
      overflows: el.scrollWidth > el.clientWidth,
      overflowX: getComputedStyle( el ).overflowX,
      rows: new Set( Array.from( el.children ).map( chip => ( chip as HTMLElement ).offsetTop ) ).size
    } ) );
    expect( metrics.overflows ).toBe( true );
    expect( metrics.overflowX ).toBe( "auto" );
    expect( metrics.rows ).toBe( 1 );
  } );
} );

test.describe( "blog year archive layout", () => {
  expectNoHorizontalOverflow( `/blog/archives/${YEAR}`, { waitForSelector: ".blog-archive__month" } );
} );
