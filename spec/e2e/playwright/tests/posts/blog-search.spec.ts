import { test, expect } from "@playwright/test";
import { app, appMake } from "../../support/on-rails";
import { expectNoHorizontalOverflow } from "../../helpers/overflow.helper";

const CARDS = ".post-list .post-card";
const letters = ( ) => Array.from( { length: 10 }, ( ) => String.fromCharCode( 97 + Math.floor( Math.random( ) * 26 ) ) ).join( "" );

let WORD: string;
let TAG: string;
let CATEGORY_LABEL: string;
let categorySlug: string;
let taggedPostPath: string;

// A worker can rerun this without reimporting the file, so fresh names are made here, not at load.
test.beforeAll( async () => {
  WORD = letters( );
  TAG = letters( );
  CATEGORY_LABEL = `Search stories ${WORD}`;
  await app( "enable_feature_flag", { key: "blog_v2" } );
  const user = await appMake( "create", "user", {} );
  const category = await appMake( "create", "blog_category", { label: CATEGORY_LABEL } ) as Record<string, unknown>;
  categorySlug = category.slug as string;
  const base = { user_id: user.id, parent_type: "Site", parent_id: category.site_id, blog_category_id: category.id };
  await app( "create_post", { ...base, title: `Pink riverweeds ${WORD}` } );
  const tagged = await app( "create_post", { ...base, title: "Tagged riverweeds", tag_list: TAG } ) as Record<string, unknown>;
  await app( "create_post", { ...base, title: `Mentions ${TAG} in the title only` } );
  taggedPostPath = `/blog/${tagged.id}`;
} );

test.describe( "blog search", () => {
  test( "browses categories, then shows results as you type", async ( { page } ) => {
    await page.goto( "/blog/search" );
    await expect( page.getByRole( "heading", { name: "Search the blog" } ) ).toBeVisible();
    await expect( page.getByRole( "link", { name: CATEGORY_LABEL, exact: true } ) )
      .toHaveAttribute( "href", `/blog/category/${categorySlug}` );

    await page.getByRole( "searchbox", { name: "Search for posts by keyword" } ).fill( WORD );
    await expect( page.locator( CARDS ) ).toHaveCount( 1 );
    await expect( page.locator( CARDS ).first() ).toContainText( `Pink riverweeds ${WORD}` );
    await expect( page.locator( ".post-list-count" ) ).toHaveText( "1 post" );
    await expect( page.getByRole( "link", { name: CATEGORY_LABEL, exact: true } ) ).toHaveCount( 0 );
    expect( new URL( page.url() ).search ).toBe( `?q=${WORD}` );
  } );

  test( "lists only posts with a tag followed from a post", async ( { page } ) => {
    await page.goto( taggedPostPath );
    await page.getByRole( "link", { name: TAG, exact: true } ).click();
    await expect( page ).toHaveURL( `/blog/search?tag=${TAG}` );
    await expect( page.locator( CARDS ) ).toHaveCount( 1 );
    await expect( page.locator( CARDS ).first() ).toContainText( "Tagged riverweeds" );
    await expect( page.locator( ".post-list-count" ) ).toHaveText( `1 post tagged ${TAG}` );
  } );
} );

test.describe( "blog search without JavaScript", () => {
  test.use( { javaScriptEnabled: false } );

  test( "submits the search form", async ( { page } ) => {
    await page.goto( "/blog/search" );
    await page.getByRole( "searchbox" ).fill( WORD );
    await page.getByRole( "searchbox" ).press( "Enter" );
    await expect( page ).toHaveURL( `/blog/search?q=${WORD}` );
    await expect( page.locator( CARDS ) ).toHaveCount( 1 );
  } );
} );

test.describe( "blog search layout before searching", () => {
  expectNoHorizontalOverflow( "/blog/search", { waitForSelector: ".blog-search__browse" } );
} );

test.describe( "blog search layout with results", () => {
  expectNoHorizontalOverflow( ( ) => `/blog/search?q=${WORD}`, { waitForSelector: ".post-card" } );
} );
