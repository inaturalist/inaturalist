import { test, expect } from "@playwright/test";
import { app, appMake } from "../../support/on-rails";
import { expectNoHorizontalOverflow } from "../../helpers/overflow.helper";

const RUN = `${Date.now( )}-${Math.random( ).toString( 36 ).slice( 2, 8 )}`;

const createPosts = async ( cover: boolean ) => {
  const user = await appMake( "create", "user", {} );
  const category = await appMake( "create", "blog_category", { label: `Landing ${cover ? "cover" : "plain"} ${RUN}` } );
  const base = {
    user_id: user.id, parent_type: "Site", parent_id: category.site_id, blog_category_id: category.id, cover
  };
  for ( let i = 0; i < 3; i += 1 ) {
    await app( "create_post", { ...base, title: `Landing ${cover ? "cover" : "plain"} ${RUN} ${i}` } );
  }
  return app( "create_post", { ...base, title: `Featured ${cover ? "cover" : "plain"} ${RUN}`, featured: true } );
};

test.describe.configure( { mode: "serial" } );

test.beforeAll( async ( ) => {
  await app( "enable_feature_flag", { key: "blog_v2" } );
} );

test.describe( "blog landing without covers", ( ) => {
  test.beforeAll( async ( ) => { await createPosts( false ); } );

  test( "leads with the featured post", async ( { page } ) => {
    await page.goto( "/blog" );
    await expect( page.locator( ".post-card--hero .post-card__title" ) ).toHaveText( `Featured plain ${RUN}` );
    await expect( page.locator( ".blog-landing__side .post-card" ) ).toHaveCount( 2 );
  } );

  test( "searches from the header and links to the newsletter", async ( { page } ) => {
    await page.goto( "/blog" );
    const searchButton = page.getByRole( "button", { name: "Search" } );
    await expect( searchButton ).toHaveAttribute( "aria-expanded", "false" );
    await searchButton.click( );
    await page.getByRole( "searchbox", { name: "Search" } ).fill( "Featured plain" );
    await page.keyboard.press( "Enter" );
    await expect( page ).toHaveURL( /\/blog\/search\?q=Featured\+plain/ );
    await page.goto( "/blog" );
    const newsletter = page.getByRole( "region", { name: "The Nature Notice" } );
    await expect( newsletter.getByRole( "link", { name: "Sign up" } ) )
      .toHaveAttribute( "href", "/pages/newsletter#subscribe" );
  } );

  expectNoHorizontalOverflow( "/blog", { waitForSelector: ".blog-landing__featured" } );
} );

test.describe( "blog landing with covers", ( ) => {
  test.beforeAll( async ( ) => { await createPosts( true ); } );

  test.describe( "on a phone", ( ) => {
    test.use( { hasTouch: true, isMobile: true, viewport: { width: 390, height: 844 } } );

    test( "runs the featured images edge to edge", async ( { page } ) => {
      await page.goto( "/blog" );
      await expect( page.locator( ".post-card--hero .post-card__title" ) ).toHaveText( `Featured cover ${RUN}` );
      const box = await page.locator( ".post-card--hero img.post-card__img" ).boundingBox( );
      expect( box?.x ).toBe( 0 );
      expect( box?.width ).toBe( 390 );
    } );
  } );

  expectNoHorizontalOverflow( "/blog", { waitForSelector: ".blog-landing__featured" } );
} );
