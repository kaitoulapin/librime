#include <initializer_list>

#include <rime_api.h>

int main() {
  auto* api = rime_get_api();
  if (!api || !api->get_version())
    return 1;

  api->setup(nullptr);
  for (auto module : {"core", "dict", "gears", "levers"}) {
    if (!RimeFindModule(module))
      return 2;
  }

  api->initialize(nullptr);
  auto session = api->create_session();
  if (session)
    api->destroy_session(session);
  api->finalize();
  return session ? 0 : 3;
}
