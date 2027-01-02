-- The For Business page's text, editable in the CMS (Content). Empty means the page's own wording. Adds one column only: who can read
-- and change site_content stays as it is (everyone reads it, only a BottlesUp admin updates it).

alter table public.site_content add column business_page jsonb;

alter table public.site_content add constraint site_content_business_page_shape
  check (business_page is null or (jsonb_typeof(business_page) = 'object' and char_length(business_page::text) <= 20000));
