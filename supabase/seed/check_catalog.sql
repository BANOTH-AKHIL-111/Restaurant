-- The catalog is seeded per branch by open_restaurant after phone verification.
-- Local resets confirm the role catalog without creating a customer or credentials.
do $$
begin
  if (select count(*) from public.roles where code in ('owner','manager','waiter','chef','cashier','cleaner','other')) <> 7 then
    raise exception 'Role catalog is incomplete';
  end if;
end $$;
