import { test, expect } from "@playwright/test";
import { app, appMake } from "../../support/on-rails";
import { expectNoHorizontalOverflow } from "../../helpers/overflow.helper";

const CARDS = ".post-list .post-card";
const RUN = `${Date.now( )}-${Math.random( ).toString( 36 ).slice( 2, 8 )}`;
const CATEGORY_LABEL = `Riverweeds ${RUN}`;

test.beforeAll( async () => {
  await app( "enable_feature_flag", { key: "blog_v2" } );
  const user = await appMake( "create", "user", {} );
  const category = await appMake( "create", "blog_category", { label: CATEGORY_LABEL } );
  const base = { user_id: user.id, parent_type: "Site", parent_id: category.site_id };
  for ( let i = 0; i < 2; i += 1 ) {
    await app( "create_post", { ...base, title: `${CATEGORY_LABEL} post ${i}`, blog_category_id: category.id } );
  }
  for ( let i = 0; i < 5; i += 1 ) {
    const extra = await appMake( "create", "blog_category", { label: `Wildlife stories ${RUN} ${i}` } );
    await app( "create_post", { ...base, blog_category_id: extra.id } );
  }
  for ( let i = 0; i < 10; i += 1 ) {
    await app( "create_post", { ...base, title: `Uncategorized post ${RUN} ${i}` } );
  }
} );

test.describe( "blog post list", () => {
  test( "filters by category chip without reloading", async ( { page } ) => {
    await page.goto( "/blog" );
    await expect( page.locator( CARDS ) ).toHaveCount( 9 );
    await page.evaluate( () => { ( window as unknown as { marker: boolean } ).marker = true; } );

    const chip = page.getByRole( "button", { name: CATEGORY_LABEL } );
    await chip.click();
    await expect( chip ).toHaveAttribute( "aria-pressed", "true" );
    await expect( page.locator( CARDS ) ).toHaveCount( 2 );
    await expect( page.locator( CARDS ).first() ).toContainText( CATEGORY_LABEL );
    expect( await page.evaluate( () => ( window as unknown as { marker?: boolean } ).marker ) ).toBe( true );
    expect( new URL( page.url() ).pathname ).toBe( "/blog" );
  } );

  test( "loads the next page in place", async ( { page } ) => {
    await page.goto( "/blog" );
    await expect( page.locator( CARDS ) ).toHaveCount( 9 );
    await page.getByRole( "button", { name: "Load more posts" } ).click();
    await expect.poll( () => page.locator( CARDS ).count() ).toBeGreaterThan( 9 );
    expect( await page.locator( CARDS ).count() ).toBeLessThanOrEqual( 18 );
    await expect( page.locator( CARDS ).nth( 9 ) ).toBeFocused();
  } );
} );

test.describe( "category chips on a narrow desktop window", () => {
  test( "wrap instead of overflowing", async ( { page } ) => {
    await page.setViewportSize( { width: 600, height: 900 } );
    await page.goto( "/blog" );
    const chips = page.locator( ".post-list-chips" );
    const metrics = await chips.evaluate( el => ( {
      overflows: el.scrollWidth > el.clientWidth,
      rows: new Set( Array.from( el.children ).map( chip => ( chip as HTMLElement ).offsetTop ) ).size
    } ) );
    expect( metrics.overflows ).toBe( false );
    expect( metrics.rows ).toBeGreaterThan( 1 );
  } );
} );

test.describe( "category chips on a phone", () => {
  test.use( { hasTouch: true, isMobile: true, viewport: { width: 390, height: 844 } } );

  test( "stay on one row that scrolls sideways", async ( { page } ) => {
    await page.goto( "/blog" );
    const chips = page.locator( ".post-list-chips" );
    const metrics = await chips.evaluate( el => ( {
      overflows: el.scrollWidth > el.clientWidth,
      rows: new Set( Array.from( el.children ).map( chip => ( chip as HTMLElement ).offsetTop ) ).size
    } ) );
    expect( metrics.overflows ).toBe( true );
    expect( metrics.rows ).toBe( 1 );
  } );

  test( "show the recent posts as rows", async ( { page } ) => {
    await page.goto( "/blog" );
    await expect( page.locator( `${CARDS} .post-card__img` ).first() ).toHaveCSS( "width", "96px" );
  } );
} );

test.describe( "blog post list without JavaScript", () => {
  test.use( { javaScriptEnabled: false } );

  test( "still lists posts and links to the archive", async ( { page } ) => {
    await page.goto( "/blog" );
    await expect( page.locator( CARDS ) ).toHaveCount( 9 );
    await expect( page.getByRole( "link", { name: "View blog archive" } ) ).toHaveAttribute( "href", "/blog/archives" );
  } );
} );

test.describe( "blog post list layout", () => {
  expectNoHorizontalOverflow( "/blog", { waitForSelector: ".post-list-island" } );
} );
