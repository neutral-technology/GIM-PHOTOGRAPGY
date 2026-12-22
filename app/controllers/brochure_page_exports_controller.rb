class BrochurePageExportsController < ApplicationController
  include Pundit::Authorization

  before_action :authenticate_user!
  before_action :set_brochure
  before_action :authorize_brochure
  before_action :set_page, only: %i[image jpeg pdf]

  def image
    export_single_page(:png)
  end

  def jpeg
    export_single_page(:jpeg)
  end

  def pdf
    export_single_page(:pdf)
  end

  def selected_pdf
    selected_ids = Array(params[:page_ids])
      .reject(&:blank?)
      .map(&:to_s)
      .uniq

    if selected_ids.empty?
      redirect_to edit_layout_brochure_path(@brochure),
                  alert: 'Veuillez sélectionner au moins une page.'
      return
    end

    @pages = @brochure.pages
      .includes(blocks: { image_attachment: :blob })
      .where(id: selected_ids)
      .to_a

    # Never silently export only part of the requested selection.
    raise ActiveRecord::RecordNotFound, 'Some selected pages do not belong to this brochure.' unless @pages.size == selected_ids.size

    html = render_export_document(@pages)

    pdf = Grover.new(
      html,
      **grover_options
    ).to_pdf

    send_data pdf,
      filename: "#{export_filename}-selection.pdf",
      type: 'application/pdf',
      disposition: 'attachment'
  end

  private

  def set_brochure
    @brochure = Brochure
      .includes(pages: { blocks: { image_attachment: :blob } })
      .find(params[:brochure_id])
  end

  def authorize_brochure
    authorize @brochure, :show?
  end

  def set_page
    @page = @brochure.pages
      .includes(blocks: { image_attachment: :blob })
      .find(params[:id])
  end

  def export_single_page(format)
    html = render_export_document([@page], single_page: true)

    grover = Grover.new(
      html,
      **grover_options
    )

    case format
    when :png
      data = grover.to_png
      extension = 'png'
      content_type = 'image/png'
    when :jpeg
      data = grover.to_jpeg
      extension = 'jpg'
      content_type = 'image/jpeg'
    when :pdf
      data = grover.to_pdf
      extension = 'pdf'
      content_type = 'application/pdf'
    end

    send_data data,
      filename: "#{export_filename}-page-#{@page.position}.#{extension}",
      type: content_type,
      disposition: 'attachment'
  end

  def render_export_document(pages, single_page: false)
    @pdf_export = true
    @editing = false
    @single_page_export = single_page

    render_to_string(
      template: 'brochure_page_exports/document',
      layout: 'pdf',
      formats: [:html],
      locals: {
        pages: pages
      }
    )
  end

  def grover_options
    invitation = @brochure.invitation?

    viewport = if invitation
      { width: 395, height: 844 }
    else
      { width: 1123, height: 785 }
    end

    {
      display_url: request.base_url,
      wait_until: 'networkidle0',
      timeout: 60_000,
      viewport: viewport,
      full_page: true,
      print_background: true,
      prefer_css_page_size: true,
      margin: {
        top: '0',
        right: '0',
        bottom: '0',
        left: '0'
      },
      launch_args: [
        '--no-sandbox',
        '--disable-setuid-sandbox',
        '--disable-gpu',
        '--disable-dev-shm-usage',
        '--font-render-hinting=none'
      ]
    }
  end

  def export_filename
    @brochure.title.parameterize.presence || 'brochure'
  end
end
