defmodule KioskDemoWeb.Router do
  use KioskDemoWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {KioskDemoWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug KioskDemoWeb.Plugs.ContentSecurityPolicy
  end

  pipeline :dev_pages do
    plug KioskDemoWeb.Plugs.DevPages
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/", KioskDemoWeb do
    pipe_through :browser

    live "/", HomeLive
    get "/loading", LoadingController, :show
  end

  scope "/", KioskDemoWeb do
    pipe_through [:dev_pages, :browser]

    # An open page can move to another one of the same live_session without a new request, which
    # would skip the pipelines. So these have a live_session of their own.
    live_session :dev_pages do
      live "/dashboard", DashboardLive
      live "/gpio", GPIOLive
    end
  end

  # Other scopes may use custom stacks.
  # scope "/api", KioskDemoWeb do
  #   pipe_through :api
  # end

  # Enable LiveDashboard for demonstration purposes
  #
  import Phoenix.LiveDashboard.Router

  scope "/dev" do
    pipe_through [:dev_pages, :browser]

    live_dashboard "/dashboard",
      metrics: KioskDemoWeb.Telemetry,
      csp_nonce_assign_key: :csp_nonce
  end
end
